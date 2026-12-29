defmodule YabetWeb.PageControllerTest do
  use YabetWeb.ConnCase, async: true

  test "the landing page explains how an event runs", %{conn: conn} do
    conn = get(conn, ~p"/")
    body = html_response(conn, 200)

    assert body =~ "Run your bingo entirely from Discord"
    assert body =~ "Only event organisers need an account."
    assert body =~ "How it works"
  end

  # `YabetWeb.Layouts.root/1` is a `~H` sigil rather than a template file, and a
  # `<script>` inside one is the part most likely to break silently: HEEx has to
  # pass its curly braces through untouched for the theme to apply before paint.
  test "the root layout wraps the page in the document skeleton", %{conn: conn} do
    conn = get(conn, ~p"/")
    body = html_response(conn, 200)

    assert body =~ "<!DOCTYPE html>"
    assert body =~ ~s(lang="en")
    assert body =~ ~s(name="csrf-token")
    assert body =~ "YABET"

    # Straight from the theme script, braces and all.
    assert body =~ ~s|localStorage.getItem("phx:theme")|
    assert body =~ ~s|document.documentElement.setAttribute("data-theme", systemTheme())|
  end

  test "every icon the page links to is served", %{conn: conn} do
    icons =
      conn
      |> get(~p"/")
      |> html_response(200)
      |> LazyHTML.from_document()
      |> LazyHTML.query("link[rel=icon], link[rel=apple-touch-icon]")
      |> LazyHTML.attribute("href")

    assert length(icons) == 3

    for icon <- icons do
      assert conn |> get(icon) |> response(200)
    end
  end
end
