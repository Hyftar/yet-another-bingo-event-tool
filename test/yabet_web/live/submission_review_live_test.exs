defmodule YabetWeb.SubmissionReviewLiveTest do
  use YabetWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Yabet.AccountsFixtures

  # These pages are behind authentication, so every test needs a session.
  setup %{conn: conn} do
    %{conn: sign_in(conn, bootstrap_admin())}
  end

  test "lists the pending queue and selects the first submission", %{conn: conn} do
    {:ok, _live, html} = live(conn, ~p"/app/submissions")

    assert html =~ "Review queue"
    assert html =~ "Twisted bow"
    assert html =~ "Open the Discord message"
  end

  test "selecting a submission swaps the detail pane", %{conn: conn} do
    {:ok, live, _html} = live(conn, ~p"/app/submissions")

    html = live |> element("button[phx-value-id=s3]") |> render_click()

    assert html =~ "Voidwaker hilt"
  end

  # TODO: replace with a real assertion once `approve` calls into `Yabet.Bingo`.
  test "approving is still a placeholder", %{conn: conn} do
    {:ok, live, _html} = live(conn, ~p"/app/submissions")

    assert live |> element("button", "Approve") |> render_click() =~
             "Approving is not implemented yet."
  end
end
