defmodule YabetWeb.TileLiveTest do
  use YabetWeb.ConnCase, async: true

  alias Yabet.Bingo

  import Phoenix.LiveViewTest
  import Yabet.AccountsFixtures
  import Yabet.Fixtures

  setup %{conn: conn} do
    event = event()
    team = team(event)
    tile = hd(board(event).tiles)

    %{
      conn: sign_in(conn, bootstrap_admin()),
      event: event,
      team: team,
      tile: tile,
      root: root(tile)
    }
  end

  defp open(context) do
    {:ok, live, _html} =
      live(context.conn, ~p"/app/events/#{context.event.id}/tiles/#{context.tile.id}")

    live
  end

  defp requirements(tile), do: Bingo.get_tile!(tile.id, load: [:requirements]).requirements
  defp goals(tile), do: tile |> requirements() |> Enum.reject(&(&1.kind == :group))

  test "saves the name and points", context do
    live = open(context)

    live
    |> form("#tile-form", form: %{name: "Any Zulrah unique", points: 5})
    |> render_submit()

    assert %{name: "Any Zulrah unique", points: 5} = Bingo.get_tile!(context.tile.id)
  end

  test "searches for items and adds several in a row", context do
    whip = item(%{name: "Abyssal whip", collection_log: true})
    dagger = item(%{name: "Abyssal dagger"})
    live = open(context)

    live |> element("#add-item-#{context.root.id}") |> render_click()
    live |> form("#item-search", search: %{query: "abyssal"}) |> render_change()
    assert has_element?(live, "#items-#{whip.id}")

    live
    |> form("#item-search", search: %{query: "abyssal", collection_log_only: true})
    |> render_change()

    refute has_element?(live, "#items-#{dagger.id}")

    live |> element("#items-#{whip.id}") |> render_click()
    assert has_element?(live, "#added", "Abyssal whip")
    assert [%{item_id: item_id, quantity: 1} = goal] = goals(context.tile)
    assert item_id == whip.id

    live |> element("#close-add") |> render_click()
    refute has_element?(live, "#add-goal")
    assert has_element?(live, "#requirement-#{goal.id}")
  end

  test "adds a metric goal and warns that it needs a competition", context do
    live = open(context)

    live |> element("#add-metric-#{context.root.id}") |> render_click()
    live |> form("#metric-goal", goal: %{metric: "zulrah", target: 500}) |> render_submit()

    assert [%{metric: "zulrah", target: 500}] = goals(context.tile)
    assert render(live) =~ "Wise Old Man competition ID"
  end

  test "adds and configures a group", context do
    live = open(context)

    live |> element("#add-group-#{context.root.id}") |> render_click()
    group = Enum.find(requirements(context.tile), &(&1.parent_id == context.root.id))

    live |> form("#configure-#{group.id}", operator: "count") |> render_change()
    live |> form("#configure-#{group.id}", required_count: 3) |> render_change()

    assert %{operator: :count, required_count: 3} = Bingo.get_requirement!(group.id)
    assert render(live) =~ "cannot be completed"
  end

  test "a group that counts duplicates can ask for more than it holds", context do
    group = Bingo.add_group!(%{parent_id: context.root.id, operator: :count, required_count: 3})
    Bingo.add_group!(%{parent_id: group.id})
    live = open(context)

    live |> form("#configure-#{group.id}", operator: "total") |> render_change()

    assert %{operator: :total, required_count: 3} = Bingo.get_requirement!(group.id)
    assert has_element?(live, "#configure-#{group.id} input[name=required_count]")
    # A nested group only ever counts once, so that alone is not enough.
    assert has_element?(live, "#configure-#{group.id} + span.text-warning")

    item_goal(group)
    live = open(context)
    refute has_element?(live, "#configure-#{group.id} + span.text-warning")
  end

  test "moves what is dragged", context do
    [a, b] = for _n <- 1..2, do: item_goal(context.root)
    group = Bingo.add_group!(%{parent_id: context.root.id})
    live = open(context)

    render_hook(live, "move-requirement", %{id: b.id, parent_id: context.root.id, index: 0})
    render_hook(live, "move-requirement", %{id: a.id, parent_id: group.id, index: 0})

    assert has_element?(live, "#children-#{group.id} #requirement-#{a.id}")
    assert Bingo.get_requirement!(a.id).parent_id == group.id

    assert render_hook(live, "move-requirement", %{id: group.id, parent_id: group.id, index: 0}) =~
             "could not be saved"
  end

  test "does not touch another tile's goals", context do
    foreign = event() |> board() |> Map.fetch!(:tiles) |> hd() |> root() |> item_goal()
    live = open(context)

    render_hook(live, "remove-requirement", %{id: foreign.id})
    render_hook(live, "configure-requirement", %{requirement_id: foreign.id, quantity: "9"})

    assert Bingo.get_requirement!(foreign.id).quantity == 1
  end

  test "removes a goal, unless something approved counts towards it", context do
    goal = item_goal(context.root)
    player = participant(context.event, %{team_id: context.team.id})
    approved = Bingo.approve_submission!(submission(player), %{requirement_id: goal.id})
    live = open(context)

    assert live |> element("#remove-#{goal.id}") |> render_click() =~ "Un-approve them"
    assert has_element?(live, "#requirement-#{goal.id}")

    Bingo.unapprove_submission!(approved)
    live |> element("#remove-#{goal.id}") |> render_click()
    refute has_element?(live, "#requirement-#{goal.id}")
  end

  test "forces the tile complete for a team, and undoes it", context do
    live = open(context)

    live |> element("#force-#{context.team.id}") |> render_click()
    assert has_element?(live, "#team-#{context.team.id}", "Completed by an admin")

    live |> element("#undo-force-#{context.team.id}") |> render_click()
    assert has_element?(live, "#team-#{context.team.id}", "Not completed")
  end

  test "a tile that is not on this event's board sends you away", context do
    other = event()
    path = ~p"/app/events/#{other.id}/tiles/#{context.tile.id}"

    assert {:error, {:live_redirect, %{to: "/app"}}} = live(context.conn, path)
  end

  test "an item can illustrate the tile, and be taken off again", context do
    whip = item(%{name: "Abyssal whip", image: "Abyssal whip.png"})
    live = open(context)
    board = ~p"/app/events/#{context.event.id}"

    live |> element("#choose-image") |> render_click()
    live |> form("#item-search", search: %{query: "abyssal"}) |> render_change()
    live |> element("#items-#{whip.id}") |> render_click()

    refute has_element?(live, "#add-goal")
    assert has_element?(live, "#tile-image", "Abyssal whip")
    assert goals(context.tile) == []

    {:ok, page, _html} = live(context.conn, board)
    assert has_element?(page, "#tile-#{context.tile.id} img[src*='Abyssal']")

    live |> element("#clear-image") |> render_click()
    assert Bingo.get_tile!(context.tile.id).image_item_id == nil

    {:ok, page, _html} = live(context.conn, board)
    refute has_element?(page, "#tile-#{context.tile.id} img")
  end

  test "says nothing about teams when there are none", context do
    Ash.destroy!(context.team)
    refute has_element?(open(context), "#force-complete")
  end

  test "leaves when another admin's resize takes the tile away", context do
    event = event()
    board = board(event, 4)
    last = List.last(board.tiles)
    {:ok, live, _html} = live(context.conn, ~p"/app/events/#{event.id}/tiles/#{last.id}")

    Bingo.resize_board!(board, 3)
    send(live.pid, :submissions_changed)

    assert_redirect(live, ~p"/app/events/#{event.id}")
  end

  test "puts removed goals and groups back as they were, latest first", context do
    group = Bingo.add_group!(%{parent_id: context.root.id, operator: :count, required_count: 2})
    whip = item_goal(group, %{item_id: item(%{name: "Abyssal whip"}).id, quantity: 3})
    after_it = item_goal(context.root)
    player = participant(context.event, %{team_id: context.team.id})
    submission = Bingo.approve_submission!(submission(player), %{requirement_id: whip.id})
    Bingo.unapprove_submission!(submission)

    fields =
      &Map.take(&1, [
        :id,
        :kind,
        :parent_id,
        :position,
        :operator,
        :required_count,
        :quantity,
        :item_id
      ])

    before = context.tile |> requirements() |> Enum.map(fields) |> Enum.sort()
    live = open(context)

    live |> element("#remove-#{whip.id}") |> render_click()
    assert has_element?(live, "#removed", "Abyssal whip")
    live |> element("#remove-#{group.id}") |> render_click()
    assert context.tile |> goals() |> Enum.map(& &1.id) == [after_it.id]

    live |> element("#undo-remove") |> render_click()
    live |> element("#undo-remove") |> render_click()

    refute has_element?(live, "#removed")
    assert context.tile |> requirements() |> Enum.map(fields) |> Enum.sort() == before
    assert Bingo.get_submission!(submission.id).requirement_id == whip.id
  end

  test "says so when the group a removed goal was in is gone", context do
    group = Bingo.add_group!(%{parent_id: context.root.id})
    goal = item_goal(group)
    live = open(context)

    live |> element("#remove-#{goal.id}") |> render_click()
    {:ok, removed} = Yabet.Bingo.RemovedRequirement.remove(group)

    assert live |> element("#undo-remove") |> render_click() =~ "could not be put back"
    assert goals(context.tile) == []

    # Kept, for when the other admin takes that back.
    :ok = Yabet.Bingo.RemovedRequirement.restore(removed)
    live |> element("#undo-remove") |> render_click()
    assert context.tile |> goals() |> Enum.map(& &1.id) == [goal.id]
  end

  test "does not blame submissions when another admin already removed the goal", context do
    goal = item_goal(context.root)
    live = open(context)
    Bingo.remove_requirement!(goal)

    refute live |> element("#remove-#{goal.id}") |> render_click() =~ "Un-approve them"
    refute has_element?(live, "#requirement-#{goal.id}")
    refute has_element?(live, "#removed")
  end
end
