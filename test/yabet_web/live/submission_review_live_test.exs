defmodule YabetWeb.SubmissionReviewLiveTest do
  use YabetWeb.ConnCase, async: true

  alias Yabet.Bingo

  import Phoenix.LiveViewTest
  import Yabet.AccountsFixtures
  import Yabet.Fixtures

  # These pages are behind authentication, so every test needs a session.
  setup %{conn: conn} do
    event = event(%{name: "Wilderness Week"})
    team = team(event)
    tile = hd(board(event).tiles)
    admin = bootstrap_admin()

    %{
      anonymous: conn,
      conn: sign_in(conn, admin),
      admin: admin,
      event: event,
      team: team,
      goal: item_goal(root(tile), %{item_id: item(%{name: "Voidwaker hilt"}).id}),
      player: participant(event, %{team_id: team.id, discord_username: "Odablock"})
    }
  end

  defp at(time), do: %{submitted_at: time}

  test "says so when there is nothing to review", %{conn: conn} do
    {:ok, live, _html} = live(conn, ~p"/app/submissions")
    assert render(live) =~ "Nothing here"
  end

  test "opens on the oldest and lets another be picked", %{conn: conn, player: player} do
    newer = submission(player, at(~U[2026-08-23 15:00:00.000000Z]))
    older = submission(player, at(~U[2026-08-23 14:02:00.000000Z]))

    {:ok, live, _html} = live(conn, ~p"/app/submissions")
    assert has_element?(live, "#screenshot-#{older.id}")

    live |> element("#queue-#{newer.id}") |> render_click()
    assert has_element?(live, "#screenshot-#{newer.id}")
  end

  test "approves for a goal, then moves on to the next", context do
    first = submission(context.player, at(~U[2026-08-23 14:00:00.000000Z]))
    second = submission(context.player, at(~U[2026-08-23 15:00:00.000000Z]))
    {:ok, live, _html} = live(context.conn, ~p"/app/submissions")

    live |> form("#review", review: %{requirement_id: context.goal.id}) |> render_submit()

    approved = Bingo.get_submission!(first.id)
    assert %{status: :approved, reviewed_by_id: reviewer} = approved
    assert approved.requirement_id == context.goal.id
    assert reviewer == context.admin.id

    refute has_element?(live, "#queue-#{first.id}")
    assert has_element?(live, "#screenshot-#{second.id}")
  end

  test "will not approve without a goal", %{conn: conn, player: player} do
    submission = submission(player)
    {:ok, live, _html} = live(conn, ~p"/app/submissions")

    assert live |> form("#review") |> render_submit() =~ "Pick the team and the goal"
    assert Bingo.get_submission!(submission.id).status == :pending
  end

  test "un-approves and approves again without picking anything", context do
    submission = submission(context.player)
    Bingo.approve_submission!(submission, %{requirement_id: context.goal.id})

    {:ok, live, _html} = live(context.conn, ~p"/app/submissions?status=approved")
    live |> element("#unapprove") |> render_click()
    assert Bingo.get_submission!(submission.id).status == :pending

    {:ok, live, _html} = live(context.conn, ~p"/app/submissions")
    live |> form("#review") |> render_submit()
    assert Bingo.get_submission!(submission.id).status == :approved
  end

  test "a rejected submission can still be found and approved", context do
    submission = submission(context.player)
    {:ok, live, _html} = live(context.conn, ~p"/app/submissions")
    live |> element("#reject") |> render_click()
    assert Bingo.get_submission!(submission.id).status == :rejected

    live |> element("#tab-rejected") |> render_click()
    live |> form("#review", review: %{requirement_id: context.goal.id}) |> render_submit()
    assert Bingo.get_submission!(submission.id).status == :approved
  end

  test "warns about a repost, and about a goal the team already has", context do
    image = %{data: png("same"), content_type: "image/png"}
    submission(context.player, Map.put(at(~U[2026-08-23 14:00:00.000000Z]), :image, image))
    {:ok, live, _html} = live(context.conn, ~p"/app/submissions")
    refute has_element?(live, "#duplicates")

    # Arrives while the page is open.
    repost = submission(context.player, %{image: image})
    assert render(live) =~ "The same image was already submitted."

    Bingo.approve_submission!(repost, %{requirement_id: context.goal.id})
    other = submission(context.player)
    live |> element("#queue-#{other.id}") |> render_click()
    refute has_element?(live, "#duplicates")

    live |> form("#review", review: %{requirement_id: context.goal.id}) |> render_change()
    assert has_element?(live, "#duplicates", "already has one approved")
  end

  test "keeps a half-made decision when somebody else submits", context do
    submission(context.player, at(~U[2026-08-23 14:00:00.000000Z]))
    {:ok, live, _html} = live(context.conn, ~p"/app/submissions")
    live |> form("#review", review: %{requirement_id: context.goal.id}) |> render_change()

    submission(context.player)
    render(live)

    assert has_element?(live, "#review option[selected][value='#{context.goal.id}']")
  end

  test "filters by event", context do
    submission = submission(context.player)
    other = event(%{name: "Another"})

    {:ok, live, _html} = live(context.conn, ~p"/app/submissions?event_id=#{other.id}")
    refute has_element?(live, "#queue-#{submission.id}")

    live |> form("#event-filter", event_id: context.event.id) |> render_change()
    assert has_element?(live, "#queue-#{submission.id}")
  end

  test "renders timestamps in the timezone the browser reported", %{conn: conn, player: player} do
    submission(player, at(~U[2026-08-23 14:02:00.000000Z]))
    {:ok, live, html} = live(conn, ~p"/app/submissions")

    # Nothing has been reported yet on the first render, so it is UTC.
    assert html =~ "Aug 23, 14:02 UTC"

    html = render_hook(live, YabetWeb.BrowserTimezone.event(), %{"timezone" => "Middle/Earth"})
    assert html =~ "Aug 23, 14:02 UTC"

    render_hook(live, YabetWeb.BrowserTimezone.event(), %{"timezone" => "America/Toronto"})
    assert has_element?(live, "#submission", "Aug 23, 10:02 EDT")
    assert has_element?(live, "#queue", "Aug 23, 10:02 EDT")
  end

  describe "the screenshot" do
    test "is served to admins, and nobody else", context do
      submission = submission(context.player)
      path = ~p"/app/submissions/#{submission.id}/screenshot"

      conn = get(context.conn, path)
      assert response(conn, 200) =~ "PNG"
      assert get_resp_header(conn, "content-type") == ["image/png"]
      assert get_resp_header(conn, "x-content-type-options") == ["nosniff"]

      assert redirected_to(get(context.anonymous, path)) == ~p"/log-in"
    end

    test "is a 404 when there is none", %{conn: conn} do
      assert conn |> get(~p"/app/submissions/#{Ash.UUID.generate()}/screenshot") |> response(404)
      assert conn |> get(~p"/app/submissions/nope/screenshot") |> response(404)
    end
  end
end
