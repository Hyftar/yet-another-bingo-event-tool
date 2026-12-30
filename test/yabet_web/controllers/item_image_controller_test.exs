defmodule YabetWeb.ItemImageControllerTest do
  use YabetWeb.ConnCase, async: true

  alias Yabet.Osrs.Wiki

  import ExUnit.CaptureLog
  import Phoenix.LiveViewTest, only: [rendered_to_string: 1]
  import Yabet.Fixtures

  test "shows an icon to anybody, whatever is in its name", %{conn: conn} do
    body = png()
    Req.Test.stub(Wiki, &Plug.Conn.send_resp(&1, 200, body))

    for name <- ["Black d'hide body (t).png", "??? mixture (hot).png", "Imperial rosé.png"] do
      item(%{image: name})
      html = rendered_to_string(YabetWeb.BingoComponents.ItemImage.item_image(assigns(name)))

      [src] =
        html |> LazyHTML.from_fragment() |> LazyHTML.query("img") |> LazyHTML.attribute("src")

      conn = get(conn, src)
      assert response(conn, 200) == body
      assert get_resp_header(conn, "content-type") == ["image/png"]
      assert get_resp_header(conn, "x-content-type-options") == ["nosniff"]
      assert get_resp_header(conn, "cache-control") == ["public, max-age=86400"]
      assert get_resp_header(conn, "set-cookie") == []
    end
  end

  test "has nothing for a file that is not an item's", %{conn: conn} do
    assert conn |> get(~p"/item-images/#{"Secret.png"}") |> response(404) == ""
  end

  test "has nothing while the wiki is down, and says so in the log", %{conn: conn} do
    item(%{image: "Fang.png"})
    Req.Test.stub(Wiki, &Req.Test.transport_error(&1, :timeout))

    log =
      capture_log(fn ->
        assert conn |> get(~p"/item-images/#{"Fang.png"}") |> response(404) == ""
      end)

    assert log =~ "Fang.png"
  end

  test "a busy moment is not remembered", %{conn: conn} do
    item(%{image: "Fang.png"})
    Req.Test.stub(Wiki, fn _conn -> raise RuntimeError, "no connection" end)

    conn = get(conn, ~p"/item-images/#{"Fang.png"}")
    assert response(conn, 503) == ""
    assert get_resp_header(conn, "cache-control") == ["no-store"]
    assert Yabet.Osrs.get_item_image!("Fang.png") == nil
  end

  test "has nothing for a name that makes no sense, and keeps it out of the log", %{conn: conn} do
    log =
      capture_log(fn ->
        for name <- ["a%00.png", "%20", "a%0A[error]%20b.png"] do
          assert conn |> get("/item-images/" <> name) |> response(404)
        end
      end)

    assert log == ""
  end

  defp assigns(file), do: %{__changed__: nil, file: file, class: nil, rest: %{}}
end
