defmodule YabetWeb.ItemLiveTest do
  use YabetWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Yabet.AccountsFixtures
  import Yabet.Fixtures

  setup %{conn: conn} do
    %{conn: sign_in(conn, bootstrap_admin())}
  end

  defp filter(live, params), do: live |> form("#item-filters", params) |> render_change()
  defp listed?(live, item), do: has_element?(live, "#items-#{item.id}")

  test "is only for admins" do
    assert {:error, {:redirect, _to}} = live(build_conn(), ~p"/app/items")
  end

  test "says how to get items when there are none", %{conn: conn} do
    {:ok, live, html} = live(conn, ~p"/app/items")
    assert html =~ "mix yabet.import_items"
    assert has_element?(live, "#item-count", "0 items")
  end

  test "finds items by part of the name or by game id", %{conn: conn} do
    whip = item(%{name: "Abyssal whip", game_id: 4151})
    bow = item(%{name: "Twisted bow", game_id: 20_997})
    {:ok, live, _html} = live(conn, ~p"/app/items")
    assert listed?(live, whip) and listed?(live, bow)

    for q <- ["ABYSSAL", "4151"] do
      filter(live, %{q: q})
      assert listed?(live, whip)
      refute listed?(live, bow)
    end

    # Part of an id is not an id.
    filter(live, %{q: "415"})
    refute listed?(live, whip)
    assert render(live) =~ "No item matches"

    live |> element("#clear-filters") |> render_click()
    assert listed?(live, whip) and listed?(live, bow)
  end

  test "every flag can be asked for either way", %{conn: conn} do
    yes = %{members: true, tradeable: true, obtainable: true, collection_log: true}
    yes = item(Map.put(yes, :collection_log_tabs, ["Zulrah", "Vorkath"]))
    no = item(%{members: false, tradeable: false, obtainable: false, collection_log: false})
    {:ok, live, _html} = live(conn, ~p"/app/items")

    for field <- [:members, :tradeable, :obtainable, :log],
        {value, shown, hidden} <- [{"yes", yes, no}, {"no", no, yes}] do
      filter(live, %{field => value})
      assert listed?(live, shown)
      refute listed?(live, hidden)
      filter(live, %{field => ""})
    end

    filter(live, %{log: "Vorkath"})
    assert listed?(live, yes)
    refute listed?(live, no)
  end

  test "shows what is stored about an item, and its other versions", %{conn: conn} do
    charged =
      item(%{
        name: "Trident",
        variant: "Charged",
        game_id: 11_907,
        examine: "A weapon from the deep.",
        image: "Trident.png",
        collection_log: true,
        collection_log_tabs: ["Cave Kraken"]
      })

    empty = item(%{name: "Trident", variant: "Empty", default_variant: false})
    {:ok, live, _html} = live(conn, ~p"/app/items?q=trident")
    refute has_element?(live, "#item-details")

    live |> element("#items-#{charged.id} a") |> render_click()
    assert_patch(live, ~p"/app/items?#{%{item: charged.id, q: "trident"}}")

    for text <- ["11907", "A weapon from the deep.", "Trident.png"] do
      assert has_element?(live, "#item-details", text)
    end

    assert has_element?(live, "#item-details a[href$='Special:Lookup?type=item&id=11907']")
    assert has_element?(live, "#item-log", "Cave Kraken")

    live |> element("#item-variants a", "Empty") |> render_click()
    assert has_element?(live, "#item-details", "#{empty.game_id}")

    live |> element("#close-item") |> render_click()
    refute has_element?(live, "#item-details")
    assert listed?(live, charged)
  end

  test "pages through, and past the end lands on the last page", %{conn: conn} do
    for n <- 100..151, do: item(%{name: "Item #{n}", game_id: n})
    {:ok, live, _html} = live(conn, ~p"/app/items")
    assert has_element?(live, "#items", "Item 149")
    refute has_element?(live, "#items", "Item 150")

    live |> element("#next-page") |> render_click()
    assert has_element?(live, "#items", "Item 151")
    refute has_element?(live, "#items", "Item 149")
    refute has_element?(live, "#next-page")

    {:ok, live, _html} = live(conn, ~p"/app/items?page=99999999999999999999")
    assert has_element?(live, "#item-pages", "Page 2 of 2")
  end

  test "puts up with a mangled URL", %{conn: conn} do
    item(%{name: "Abyssal whip"})

    for query <- [
          "item=nope&page=-3",
          "item=#{Ecto.UUID.generate()}",
          "page=two&members=maybe",
          "log=Renamed+since",
          "q[]=a&item[]=b&page[]=1",
          "q=%00"
        ] do
      {:ok, live, _html} = live(conn, "/app/items?" <> query)
      assert has_element?(live, "#items", "Abyssal whip")
      refute has_element?(live, "#item-details")
    end
  end
end
