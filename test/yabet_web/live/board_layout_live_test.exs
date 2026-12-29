defmodule YabetWeb.BoardLayoutLiveTest do
  use YabetWeb.ConnCase, async: true

  alias Yabet.Bingo
  alias Yabet.Bingo.ArrangeTiles

  import Phoenix.LiveViewTest
  import Yabet.AccountsFixtures
  import Yabet.Fixtures

  setup %{conn: conn} do
    event = event()
    board = board(event)
    {:ok, live, _html} = live(sign_in(conn, bootstrap_admin()), ~p"/app/events/#{event.id}")

    %{live: live, board: board, ids: Enum.map(board.tiles, & &1.id)}
  end

  defp saved(board) do
    Enum.map(Bingo.board_for_event!(board.event_id, load: [:tiles]).tiles, & &1.id)
  end

  defp shown(live) do
    live
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query("#board-grid > [data-tile-id]")
    |> LazyHTML.attribute("data-tile-id")
  end

  defp edit(live), do: live |> element("#toggle-layout") |> render_click()

  test "tiles are links until the layout is being edited", %{live: live, ids: [id | _rest]} do
    assert has_element?(live, "a#tile-#{id}")
    refute has_element?(live, "#shuffle-tiles")

    edit(live)
    refute has_element?(live, "a#tile-#{id}")
    assert has_element?(live, "#tile-#{id}[data-tile-id]")
    assert has_element?(live, "#shuffle-tiles")
    refute has_element?(live, "#undo-layout")

    edit(live)
    assert has_element?(live, "a#tile-#{id}")
    refute has_element?(live, "#shuffle-tiles")
  end

  test "dropping a tile on another swaps them, and can be undone", %{
    live: live,
    board: board,
    ids: [first, second | rest] = ids
  } do
    edit(live)
    live |> element("#board-grid") |> render_hook("swap-tiles", %{id: first, with: second})

    assert shown(live) == [second, first | rest]
    assert saved(board) == [second, first | rest]

    live |> element("#undo-layout") |> render_click()
    assert shown(live) == ids
    assert saved(board) == ids
    refute has_element?(live, "#undo-layout")
  end

  test "shuffling is undone before what came before it", %{live: live, board: board, ids: ids} do
    edit(live)
    [first, second | rest] = ids
    live |> element("#board-grid") |> render_hook("swap-tiles", %{id: first, with: second})
    live |> element("#shuffle-tiles") |> render_click()

    assert shown(live) == saved(board)
    assert Enum.sort(saved(board)) == Enum.sort(ids)

    live |> element("#undo-layout") |> render_click()
    assert saved(board) == [second, first | rest]
    live |> element("#undo-layout") |> render_click()
    assert saved(board) == ids
  end

  test "an undo another admin got in the way of says so and is gone", %{
    live: live,
    board: board,
    ids: [a, b, c | _rest]
  } do
    edit(live)
    live |> element("#board-grid") |> render_hook("swap-tiles", %{id: a, with: b})
    {:ok, _swapped} = ArrangeTiles.swap(board.id, b, c)
    now = saved(board)

    live |> element("#undo-layout") |> render_click()
    assert has_element?(live, "#flash-error")
    assert shown(live) == now
    assert saved(board) == now
    refute has_element?(live, "#undo-layout")
  end

  test "a tile that is gone cannot be swapped with", %{live: live, ids: [id | _rest] = ids} do
    edit(live)

    live
    |> element("#board-grid")
    |> render_hook("swap-tiles", %{id: id, with: Ash.UUID.generate()})

    assert has_element?(live, "#flash-error")
    assert shown(live) == ids
    refute has_element?(live, "#undo-layout")
  end
end
