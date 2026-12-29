defmodule Yabet.Bingo.BoardTest do
  use Yabet.DataCase, async: true

  alias Yabet.Bingo
  alias Yabet.Bingo.ArrangeTiles
  alias Yabet.Bingo.Scoreboard

  import Yabet.Fixtures

  defp children(tile_id, parent) do
    tile = Bingo.get_tile!(tile_id, load: [:requirements])
    tile.requirements |> Enum.filter(&(&1.parent_id == parent.id)) |> Enum.map(& &1.id)
  end

  describe "the grid" do
    test "is laid out in full for every size, each tile with its own group" do
      for size <- 3..6 do
        board = board(event(), size)

        assert length(board.tiles) == size * size
        assert Enum.all?(board.tiles, &match?([%{kind: :group, operator: :and}], &1.requirements))
      end
    end

    test "comes in four sizes and one per event" do
      event = event()

      assert {:error, _invalid} = Bingo.create_board(%{event_id: event.id, size: 7})
      board(event)
      assert {:error, _taken} = Bingo.create_board(%{event_id: event.id, size: 3})
    end

    test "grows and shrinks around the tiles already there" do
      board = board(event(), 3)
      corner = hd(board.tiles)
      Bingo.update_tile!(corner, %{name: "Corner"})

      board = Bingo.resize_board!(board, 5, load: [:tiles])
      assert length(board.tiles) == 25
      assert %{id: id, name: "Corner"} = hd(board.tiles)
      assert id == corner.id

      assert length(Bingo.resize_board!(board, 3, load: [:tiles]).tiles) == 9
    end

    test "will not shrink over a tile with something on it" do
      board = board(event(), 4)
      last = List.last(board.tiles)
      item_goal(root(last))

      assert {:error, _refused} = Bingo.resize_board(board, 3)
      assert length(Bingo.board_for_event!(board.event_id, load: [:tiles]).tiles) == 16
    end

    test "will not shrink over a tile with only a picture on it" do
      board = board(event(), 4)
      Bingo.set_tile_image!(List.last(board.tiles), item().id)

      assert {:error, _refused} = Bingo.resize_board(board, 3)
    end

    test "goes with its event" do
      event = event()
      team = team(event)
      participant = participant(event, %{team_id: team.id})
      board = board(event)
      goal = item_goal(root(hd(board.tiles)))

      participant
      |> submission()
      |> Bingo.approve_submission!(%{requirement_id: goal.id})

      assert :ok = Ash.destroy(event)
      assert Bingo.list_submissions!() == []
    end
  end

  describe "arranging the tiles" do
    setup do
      %{board: board(event())}
    end

    defp layout(board) do
      board = Bingo.board_for_event!(board.event_id, load: [:tiles])
      Map.new(board.tiles, &{&1.id, {&1.row, &1.column}})
    end

    test "swaps two and leaves the rest alone, until undone", %{board: board} do
      before = layout(board)
      [first, second | _rest] = board.tiles
      last = List.last(board.tiles)

      assert {:ok, swapped} = ArrangeTiles.swap(board.id, first.id, last.id)
      assert layout(board) == %{before | first.id => {2, 2}, last.id => {0, 0}}

      # Sharing neither tile, this does not stand in the way.
      other = Enum.at(board.tiles, 4)
      assert {:ok, _swapped} = ArrangeTiles.swap(board.id, second.id, other.id)

      assert :ok = ArrangeTiles.undo(swapped)
      assert layout(board) == %{before | second.id => {1, 1}, other.id => {0, 1}}
    end

    test "shuffles them over the same squares, whatever the size, until undone" do
      for size <- 3..6 do
        board = board(event(), size)
        before = layout(board)

        assert {:ok, shuffled} = ArrangeTiles.shuffle(board.id)
        assert Enum.sort(Map.values(layout(board))) == Enum.sort(Map.values(before))
        assert Map.keys(layout(board)) == Map.keys(before)
        # One in 9! to stay as it was, on the smallest.
        assert layout(board) != before

        assert :ok = ArrangeTiles.undo(shuffled)
        assert layout(board) == before
      end
    end

    test "takes what is on a tile along", %{board: board} do
      [tile, other | _rest] = board.tiles
      goal = item_goal(root(tile))
      Bingo.update_tile!(tile, %{name: "Zulrah"})

      assert {:ok, _swapped} = ArrangeTiles.swap(board.id, tile.id, other.id)

      moved = Bingo.get_tile!(tile.id, load: [:requirements])
      assert %{name: "Zulrah", row: 0, column: 1} = moved
      assert goal.id in Enum.map(moved.requirements, & &1.id)
    end

    test "cannot be undone once one of them has moved again", %{board: board} do
      [a, b, c | _rest] = board.tiles
      {:ok, swapped} = ArrangeTiles.swap(board.id, a.id, b.id)
      {:ok, _swapped} = ArrangeTiles.swap(board.id, b.id, c.id)
      now = layout(board)

      assert ArrangeTiles.undo(swapped) == {:error, :moved_since}
      assert layout(board) == now
    end

    test "cannot be undone once a tile went with a smaller board" do
      board = board(event(), 4)
      {:ok, swapped} = ArrangeTiles.swap(board.id, hd(board.tiles).id, List.last(board.tiles).id)
      Bingo.resize_board!(board, 3)

      assert ArrangeTiles.undo(swapped) == {:error, :moved_since}
    end

    test "refuses what is not on the board", %{board: board} do
      tile = hd(board.tiles)
      elsewhere = hd(board(event()).tiles)

      assert ArrangeTiles.swap(board.id, tile.id, elsewhere.id) == {:error, :not_found}
      assert ArrangeTiles.swap(board.id, tile.id, "nope") == {:error, :not_found}
      assert ArrangeTiles.shuffle(Ash.UUID.generate()) == {:error, :not_found}
      assert {:ok, %{moves: moves}} = ArrangeTiles.swap(board.id, tile.id, tile.id)
      assert moves == %{}
    end
  end

  describe "requirements" do
    setup do
      [tile, other | _rest] = board(event()).tiles
      %{tile: tile, root: root(tile), other: other}
    end

    test "are added at the end", %{tile: tile, root: root} do
      a = item_goal(root)
      b = Bingo.add_metric_goal!(%{parent_id: root.id, metric: "zulrah", target: 500})
      c = Bingo.add_group!(%{parent_id: root.id})

      assert children(tile.id, root) == [a.id, b.id, c.id]
    end

    test "cannot be nested in a goal, or use a metric that does not exist", %{root: root} do
      goal = item_goal(root)

      assert {:error, _not_a_group} = Bingo.add_group(%{parent_id: goal.id})

      assert {:error, _unknown} =
               Bingo.add_metric_goal(%{parent_id: root.id, metric: "zulrahh", target: 1})
    end

    test "are held to their own kind's fields by the database", %{root: root} do
      goal = item_goal(root)

      assert {:error, _shape} = Bingo.configure_requirement(goal, %{operator: :or})
      assert {:error, _shape} = Bingo.configure_requirement(root, %{metric: "zulrah"})
    end

    test "can be reordered", %{tile: tile, root: root} do
      [a, b, c] = for _n <- 1..3, do: item_goal(root)

      assert :ok = Bingo.move_requirement(c.id, root.id, 0)
      assert children(tile.id, root) == [c.id, a.id, b.id]

      assert :ok = Bingo.move_requirement(c.id, root.id, 2)
      assert children(tile.id, root) == [a.id, b.id, c.id]
    end

    test "can be moved into another group and back out", %{tile: tile, root: root} do
      group = Bingo.add_group!(%{parent_id: root.id})
      [a, b] = for _n <- 1..2, do: item_goal(group)
      c = item_goal(root)

      assert :ok = Bingo.move_requirement(c.id, group.id, 1)
      assert children(tile.id, group) == [a.id, c.id, b.id]
      assert children(tile.id, root) == [group.id]

      assert :ok = Bingo.move_requirement(a.id, root.id, 0)
      assert children(tile.id, root) == [a.id, group.id]
    end

    test "cannot be moved anywhere that makes no sense", %{root: root, other: other} do
      outer = Bingo.add_group!(%{parent_id: root.id})
      inner = Bingo.add_group!(%{parent_id: outer.id})
      goal = item_goal(root)

      assert Bingo.move_requirement(outer.id, inner.id, 0) == {:error, :inside_itself}
      assert Bingo.move_requirement(outer.id, outer.id, 0) == {:error, :inside_itself}
      assert Bingo.move_requirement(outer.id, goal.id, 0) == {:error, :not_a_group}
      assert Bingo.move_requirement(outer.id, root(other).id, 0) == {:error, :different_tile}
      assert Bingo.move_requirement(root.id, outer.id, 0) == {:error, :is_root}
      assert Bingo.move_requirement(Ash.UUID.generate(), root.id, 0) == {:error, :not_found}
    end

    test "take what is nested in them along when removed", %{tile: tile, root: root} do
      group = Bingo.add_group!(%{parent_id: root.id})
      item_goal(group)

      assert :ok = Bingo.remove_requirement(group)
      assert [_root] = Bingo.get_tile!(tile.id, load: [:requirements]).requirements
      assert {:error, _refused} = Bingo.remove_requirement(root)
    end
  end

  describe "the scoreboard" do
    setup do
      event = event()
      team = team(event)
      rival = team(event, %{team_name: "Bandos Enjoyers"})
      tile = hd(board(event).tiles)

      %{
        event: event,
        team: team,
        rival: rival,
        tile: tile,
        player: participant(event, %{team_id: team.id})
      }
    end

    defp done?(context) do
      context.event.id
      |> Scoreboard.build()
      |> Scoreboard.result(context.team.id, context.tile.id)
      |> Map.fetch!(:done?)
    end

    test "is nil without a board" do
      assert Scoreboard.build(event().id) == nil
    end

    test "counts approved submissions, and stops when they are un-approved", context do
      goal = item_goal(root(context.tile), %{quantity: 2})
      [first, second] = for _n <- 1..2, do: submission(context.player)

      first = Bingo.approve_submission!(first, %{requirement_id: goal.id})
      refute done?(context)

      Bingo.approve_submission!(second, %{requirement_id: goal.id})
      assert done?(context)

      first = Bingo.unapprove_submission!(first)
      refute done?(context)

      # It kept its goal, so nothing has to be picked again.
      Bingo.approve_submission!(first)
      assert done?(context)
    end

    test "gives a team only what is its own", context do
      goal = item_goal(root(context.tile))
      context.player |> submission() |> Bingo.approve_submission!(%{requirement_id: goal.id})

      scoreboard = Scoreboard.build(context.event.id)

      assert Scoreboard.teams_done(scoreboard, context.tile.id) |> Enum.map(& &1.id) ==
               [context.team.id]

      assert [%{tiles: 1, points: 1}, %{tiles: 0, points: 0}] = Scoreboard.standings(scoreboard)
    end

    test "counts a team's gains towards metric goals", context do
      parent_id = root(context.tile).id
      Bingo.add_metric_goal!(%{parent_id: parent_id, metric: "zulrah", target: 500})

      gain = %{event_id: context.event.id, team_id: context.team.id, metric: "zulrah"}
      Bingo.record_metric_gain!(Map.put(gain, :gained, 499))
      refute done?(context)

      Bingo.record_metric_gain!(Map.put(gain, :gained, 500))
      assert done?(context)
    end

    test "lets an admin force a tile, and take it back", context do
      Bingo.force_complete_tile!(context.tile.id, context.team.id)
      Bingo.force_complete_tile!(context.tile.id, context.team.id)
      assert done?(context)

      Bingo.undo_force_complete(context.tile.id, context.team.id)
      refute done?(context)
    end

    test "will not force a tile for a team from another event", context do
      stranger = team(event())
      assert {:error, _refused} = Bingo.force_complete_tile(context.tile.id, stranger.id)
    end
  end
end
