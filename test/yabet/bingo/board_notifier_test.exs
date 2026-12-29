defmodule Yabet.Bingo.BoardNotifierTest do
  use Yabet.DataCase, async: true

  alias Yabet.Bingo
  alias Yabet.Bingo.ArrangeTiles
  alias Yabet.Bingo.BoardNotifier
  alias Yabet.Bingo.RemovedRequirement
  alias Yabet.Bingo.Scoreboard

  import Yabet.Fixtures

  setup do
    event = event()
    team = team(event)
    board = board(event)
    [tile, other | _rest] = board.tiles
    goal = item_goal(root(tile))
    :ok = BoardNotifier.subscribe()

    %{event: event, team: team, board: board, tile: tile, other: other, goal: goal}
  end

  # Other tests send messages too, so only those about this board count. They arrive
  # before the action returns, which is what tells one action's from the next.
  defp announced?(context, action) do
    drain()
    action.()
    scoreboard = Scoreboard.build(context.event.id)
    Enum.any?(drain(), &BoardNotifier.concerns?(&1, context.event.id, scoreboard))
  end

  defp drain do
    receive do
      {:board_changed, subject} -> [subject | drain()]
    after
      0 -> []
    end
  end

  test "whatever changes a tile is announced", %{board: board, tile: tile} = context do
    root = root(tile)

    assert announced?(context, fn -> Bingo.update_tile!(tile, %{name: "Zulrah"}) end)
    assert announced?(context, fn -> Bingo.set_tile_image!(tile, item().id) end)
    assert announced?(context, fn -> ArrangeTiles.swap(board.id, tile.id, context.other.id) end)
    assert announced?(context, fn -> ArrangeTiles.shuffle(board.id) end)
    assert announced?(context, fn -> Bingo.resize_board!(board, 4) end)

    assert announced?(context, fn -> Bingo.add_group!(%{parent_id: root.id}) end)
    assert announced?(context, fn -> Bingo.configure_requirement!(root, %{operator: :or}) end)
    assert announced?(context, fn -> Bingo.move_requirement(context.goal.id, root.id, 1) end)

    assert announced?(context, fn ->
             {:ok, removed} = RemovedRequirement.remove(context.goal)
             send(self(), {:removed, removed})
           end)

    assert_received {:removed, removed}
    assert announced?(context, fn -> :ok = RemovedRequirement.restore(removed) end)
  end

  test "so is whatever counts towards one", %{event: event, team: team, tile: tile} = context do
    submission = event |> participant(%{team_id: team.id}) |> submission()

    assert announced?(context, fn ->
             Bingo.approve_submission!(submission, %{requirement_id: context.goal.id})
           end)

    assert announced?(context, fn ->
             submission.id |> Bingo.get_submission!() |> Bingo.unapprove_submission!()
           end)

    assert announced?(context, fn ->
             Bingo.record_metric_gain!(%{
               event_id: event.id,
               team_id: team.id,
               metric: "zulrah",
               gained: 1
             })
           end)

    assert announced?(context, fn -> Bingo.force_complete_tile!(tile.id, team.id) end)
    assert announced?(context, fn -> Bingo.undo_force_complete(tile.id, team.id) end)
  end

  test "and the event and its teams", %{event: event, team: team} = context do
    assert announced?(context, fn -> Bingo.rename_team!(team, "Renamed") end)
    assert announced?(context, fn -> team(event, %{team_name: "Another"}) end)
    assert announced?(context, fn -> Bingo.finish_event!(event) end)
  end

  test "a first board is, to a page that has none yet" do
    event = event()
    board(event)
    assert Enum.any?(drain(), &BoardNotifier.concerns?(&1, event.id, nil))
  end

  test "another event's board is nobody else's business", context do
    elsewhere = board(event())
    refute announced?(context, fn -> Bingo.update_tile!(hd(elsewhere.tiles), %{name: "Far"}) end)
  end
end
