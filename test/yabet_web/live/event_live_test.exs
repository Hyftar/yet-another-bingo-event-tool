defmodule YabetWeb.EventLiveTest do
  use YabetWeb.ConnCase, async: true
  use Oban.Testing, repo: Yabet.Repo

  alias Yabet.Bingo
  alias Yabet.Workers.AnnounceRegistrationWorker

  import Phoenix.LiveViewTest
  import Yabet.AccountsFixtures
  import Yabet.Fixtures

  @channel_id "700000000000000000"
  @guild_id "600000000000000000"

  # These pages are behind authentication, so every test needs a session.
  setup %{conn: conn} do
    %{conn: sign_in(conn, bootstrap_admin())}
  end

  describe "the page" do
    test "shows the event, its status and the board tab", %{conn: conn} do
      running = event(%{name: "Wilderness Week", status: :running})

      {:ok, _live, html} = live(conn, ~p"/app/events/#{running.id}")

      assert html =~ "Wilderness Week"
      assert html =~ "Running"
      assert html =~ "How big is the board?"
    end

    test "counts the teams and players entered", %{conn: conn} do
      running = event(%{status: :running})
      team(running)
      participant(running)

      {:ok, _live, html} = live(conn, ~p"/app/events/#{running.id}")

      assert html =~ "Teams"
      assert html =~ "Players"
    end

    test "switching tabs swaps the panel", %{conn: conn} do
      running = event(%{status: :running})

      {:ok, live, _html} = live(conn, ~p"/app/events/#{running.id}")

      assert live |> element("#tab-settings") |> render_click() =~ "Wise Old Man"
    end

    test "the open tab is in the URL", %{conn: conn} do
      running = event(%{status: :running})
      {:ok, live, _html} = live(conn, ~p"/app/events/#{running.id}")

      live |> element("#tab-teams") |> render_click()
      assert_patch(live, ~p"/app/events/#{running.id}?tab=teams")
      assert has_element?(live, "#tab-teams[aria-selected=true]")

      live |> element("#tab-board") |> render_click()
      assert_patch(live, ~p"/app/events/#{running.id}")
      assert has_element?(live, "#tab-board[aria-selected=true]")
    end

    test "a link opens the tab it names, with what is on it", %{conn: conn} do
      running = event(%{status: :running})
      team = team(running)

      {:ok, live, _html} = live(conn, ~p"/app/events/#{running.id}?tab=teams")
      assert has_element?(live, "#tab-teams[aria-selected=true]")
      assert render(live) =~ team.team_name

      {:ok, live, _html} = live(conn, ~p"/app/events/#{running.id}?tab=settings")
      assert has_element?(live, "#event-settings")
    end

    test "a tab there is none of shows the board", %{conn: conn} do
      running = event(%{status: :running})

      for query <- [[tab: "nope"], [tab: %{"a" => "b"}]] do
        {:ok, live, _html} = live(conn, ~p"/app/events/#{running.id}?#{query}")
        assert has_element?(live, "#tab-board[aria-selected=true]")
      end
    end

    test "an unknown event sends you back to the dashboard", %{conn: conn} do
      assert {:error, {:live_redirect, %{to: "/app"}}} =
               live(conn, ~p"/app/events/#{Ash.UUID.generate()}")
    end

    test "so does a path segment that is not an id at all", %{conn: conn} do
      assert {:error, {:live_redirect, %{to: "/app"}}} = live(conn, ~p"/app/events/nope")
    end
  end

  describe "the board" do
    test "is created at the size picked, and resized", %{conn: conn} do
      event = event()
      {:ok, live, _html} = live(conn, ~p"/app/events/#{event.id}")

      live |> element("#create-board-4") |> render_click()
      assert [tile | _rest] = tiles = tiles(event)
      assert length(tiles) == 16
      assert has_element?(live, "#tile-#{tile.id}")

      live |> form("#resize-board", size: 5) |> render_change()
      assert length(tiles(event)) == 25

      Bingo.update_tile!(List.last(tiles(event)), %{name: "In the way"})
      assert live |> form("#resize-board", size: 3) |> render_change() =~ "Clear those first"
      assert has_element?(live, "#resize-board option[selected][value='5']")
    end

    test "shows how teams are doing", %{conn: conn} do
      event = event()
      team = team(event)
      [tile | _rest] = board(event).tiles
      Bingo.force_complete_tile!(tile.id, team.id)

      {:ok, live, _html} = live(conn, ~p"/app/events/#{event.id}")
      assert has_element?(live, "#tile-#{tile.id}", "1/1 teams")
      assert has_element?(live, "#standings", team.team_name)

      live |> form("#view-team", team_id: team.id) |> render_change()
      assert has_element?(live, "#tile-#{tile.id}.border-success")
    end

    defp tiles(event), do: Bingo.board_for_event!(event.id, load: [:tiles]).tiles
  end

  describe "opening registration" do
    test "is the only transition offered on a draft", %{conn: conn} do
      draft = event(%{status: :draft, discord_channel_id: @channel_id})

      {:ok, live, _html} = live(conn, ~p"/app/events/#{draft.id}")

      assert has_element?(live, "button", "Open registration")
      refute has_element?(live, "button", "Post announcement")
    end

    test "flips the status and queues the announcement", %{conn: conn} do
      draft = event(%{status: :draft, discord_channel_id: @channel_id})

      {:ok, live, _html} = live(conn, ~p"/app/events/#{draft.id}")

      html = live |> element("button", "Open registration") |> render_click()

      assert html =~ "on its way to Discord"
      assert Bingo.get_event!(draft.id).status == :open
      assert_enqueued(worker: AnnounceRegistrationWorker, args: %{event_id: draft.id})
    end

    test "says nothing was announced when there is no channel to announce to", %{conn: conn} do
      draft = event(%{status: :draft, discord_channel_id: nil})

      {:ok, live, _html} = live(conn, ~p"/app/events/#{draft.id}")

      html = live |> element("button", "Open registration") |> render_click()

      assert html =~ "no Discord channel"
      # Still queued: the job is what reports the problem, and the event did open.
      assert_enqueued(worker: AnnounceRegistrationWorker, args: %{event_id: draft.id})
    end
  end

  describe "posting the announcement again" do
    test "queues another job", %{conn: conn} do
      open = event(%{status: :open, discord_channel_id: @channel_id})

      {:ok, live, _html} = live(conn, ~p"/app/events/#{open.id}")

      assert live |> element("button", "Post announcement") |> render_click() =~ "on its way"
      assert_enqueued(worker: AnnounceRegistrationWorker, args: %{event_id: open.id})
    end

    test "is offered mid-event too, since the dates and the pot are worth reposting", %{
      conn: conn
    } do
      running = event(%{status: :running, discord_channel_id: @channel_id})

      {:ok, live, _html} = live(conn, ~p"/app/events/#{running.id}")

      assert has_element?(live, "button:not([disabled])", "Post announcement")
    end

    test "is disabled, and warned about, with no channel set", %{conn: conn} do
      open = event(%{status: :open, discord_channel_id: nil})

      {:ok, live, html} = live(conn, ~p"/app/events/#{open.id}")

      assert html =~ "No Discord channel is set"
      assert has_element?(live, "button[disabled]", "Post announcement")
    end
  end

  describe "the event settings form" do
    setup %{conn: conn} do
      open = event(%{status: :open})
      {:ok, live, _html} = live(conn, ~p"/app/events/#{open.id}")

      live |> element("#tab-settings") |> render_click()

      %{live: live, event: open}
    end

    test "saves the ids the bot needs", %{live: live, event: event} do
      html =
        live
        |> form("#event-settings",
          form: %{discord_guild_id: @guild_id, discord_channel_id: @channel_id}
        )
        |> render_submit()

      assert html =~ "Event settings saved"

      saved = Bingo.get_event!(event.id)
      assert saved.discord_guild_id == @guild_id
      assert saved.discord_channel_id == @channel_id
    end

    test "saves a closing date and a prize pool", %{live: live, event: event} do
      live
      |> form("#event-settings",
        form: %{registration_closes_at: "2026-08-29T20:30", prize_pool: "50000000"}
      )
      |> render_submit()

      saved = Bingo.get_event!(event.id)

      # Nothing has reported a timezone, so the wall clock is read as UTC. The
      # browser also leaves the seconds off a `datetime-local` value, which does
      # not parse as a timestamp until `YabetWeb.DatetimeInput` puts them back.
      assert saved.registration_closes_at == ~U[2026-08-29 20:30:00.000000Z]
      assert saved.prize_pool == 50_000_000
    end

    test "reads a closing date in the browser's timezone and stores UTC", %{
      live: live,
      event: event
    } do
      render_hook(live, YabetWeb.BrowserTimezone.event(), %{"timezone" => "America/Toronto"})

      live
      |> form("#event-settings", form: %{registration_closes_at: "2026-08-29T20:30"})
      |> render_submit()

      # Half eight in the evening in Toronto, which in August is four hours
      # behind UTC and so half past midnight the next day.
      assert Bingo.get_event!(event.id).registration_closes_at ==
               ~U[2026-08-30 00:30:00.000000Z]
    end

    test "shows a stored date back in the browser's timezone, and names it", %{live: live} do
      render_hook(live, YabetWeb.BrowserTimezone.event(), %{"timezone" => "America/Toronto"})

      live
      |> form("#event-settings", form: %{registration_closes_at: "2026-08-29T20:30"})
      |> render_submit()

      html = render(live)

      # Round trips to the wall clock that was typed, not to the 00:30 stored.
      assert html =~ ~s(value="2026-08-29T20:30")
      assert html =~ "Registration closes (EDT)"

      # The hidden input is what tells `to_utc/2` which field to convert, so the
      # page cannot grow a datetime that quietly skips the conversion.
      assert has_element?(
               live,
               ~s(input[type="hidden"][name="form[_local_datetimes][]"][value="registration_closes_at"])
             )
    end

    # A cleared input posts `""`, not nothing, and `""` is not a number.
    test "clearing a field empties it rather than erroring", %{conn: conn} do
      open = event(%{status: :open, prize_pool: 50_000_000})

      {:ok, live, _html} = live(conn, ~p"/app/events/#{open.id}")
      live |> element("#tab-settings") |> render_click()

      live |> form("#event-settings", form: %{prize_pool: ""}) |> render_submit()

      assert Bingo.get_event!(open.id).prize_pool == nil
    end

    test "shows an error rather than saving a channel id that is too long", %{live: live} do
      html =
        live
        |> form("#event-settings", form: %{discord_channel_id: String.duplicate("9", 64)})
        |> render_submit()

      refute html =~ "Event settings saved"
    end
  end

  test "an ended event offers nothing that needs it live, and can be given more time", %{
    conn: conn
  } do
    now = DateTime.utc_now()

    attrs = %{
      status: :running,
      discord_channel_id: @channel_id,
      ends_at: DateTime.add(now, -1, :day)
    }

    ended = event(attrs)

    {:ok, live, html} = live(conn, ~p"/app/events/#{ended.id}")
    assert html =~ "Finished"
    refute has_element?(live, "button", "Finish event")
    refute has_element?(live, "button", "Post announcement")

    live |> element("#tab-settings") |> render_click()
    live |> form("#event-settings", form: %{ends_at: "2040-01-01T12:00"}) |> render_submit()

    assert has_element?(live, "button", "Finish event")
    assert Bingo.get_event!(ended.id).ends_at == ~U[2040-01-01 12:00:00.000000Z]
  end

  test "a date cannot be cleared", %{conn: conn} do
    event = event()
    {:ok, live, _html} = live(conn, ~p"/app/events/#{event.id}")

    live |> element("#tab-settings") |> render_click()

    assert live |> form("#event-settings", form: %{ends_at: ""}) |> render_submit() =~
             "is required"

    assert Bingo.get_event!(event.id).ends_at == event.ends_at
  end

  test "opening registration keeps what is being typed under settings", %{conn: conn} do
    draft = event(%{status: :draft})
    {:ok, live, _html} = live(conn, ~p"/app/events/#{draft.id}")

    live |> element("#tab-settings") |> render_click()
    live |> form("#event-settings", form: %{name: "Half typed"}) |> render_change()
    live |> element("button", "Open registration") |> render_click()

    assert has_element?(live, ~s(#event-settings input[value="Half typed"]))
    refute has_element?(live, "button", "Open registration")
  end

  test "a page left open past the end does not announce", %{conn: conn} do
    event = event(%{status: :open, discord_channel_id: @channel_id})
    {:ok, live, _html} = live(conn, ~p"/app/events/#{event.id}")
    Bingo.update_event!(event, %{ends_at: DateTime.add(DateTime.utc_now(), -1, :minute)})

    assert live |> element("button", "Post announcement") |> render_click() =~
             "This event is over"

    refute has_element?(live, "button", "Post announcement")
  end

  test "a refused resize replaces the size picker", %{conn: conn} do
    event = event()
    event |> board(4) |> Map.fetch!(:tiles) |> List.last() |> root() |> item_goal()
    {:ok, live, _html} = live(conn, ~p"/app/events/#{event.id}")

    live |> form("#resize-board", %{size: "3"}) |> render_change()

    refute has_element?(live, "#board-size-0")
    assert has_element?(live, "#board-size-1 option[selected]", "4")
  end

  test "a running event can be finished by hand", %{conn: conn} do
    event = event(%{status: :open})
    {:ok, live, _html} = live(conn, ~p"/app/events/#{event.id}")

    assert live |> element("#finish-event[data-confirm]") |> render_click() =~
             "The event is finished"

    refute has_element?(live, "#finish-event")
    assert has_element?(live, "h1", "Finished")
    assert Bingo.get_event!(event.id).status == :finished
  end

  test "an event that has not started has nothing to finish", %{conn: conn} do
    event = event(%{status: :open, starts_at: DateTime.add(DateTime.utc_now(), 1, :day)})
    {:ok, live, _html} = live(conn, ~p"/app/events/#{event.id}")

    refute has_element?(live, "#finish-event")
    assert render_hook(live, "finish-event", %{}) =~ "Only an event that is running"
    assert Bingo.get_event!(event.id).status == :open
  end

  test "picks up what another admin changed", %{conn: conn} do
    event = event(%{status: :open, discord_channel_id: nil})
    {:ok, live, _html} = live(conn, ~p"/app/events/#{event.id}")
    Bingo.update_event!(event, %{name: "Renamed", discord_channel_id: @channel_id})
    send(live.pid, :submissions_changed)

    assert has_element?(live, "h1", "Renamed")
    assert has_element?(live, "button:not([disabled])", "Post announcement")
  end

  test "a finished event can be reopened", %{conn: conn} do
    event = event(%{status: :open})
    {:ok, live, _html} = live(conn, ~p"/app/events/#{event.id}")

    live |> element("#finish-event") |> render_click()
    assert live |> element("#reopen-event") |> render_click() =~ "open again"

    assert has_element?(live, "#finish-event")
    refute has_element?(live, "#reopen-event")
  end

  test "reopening past the end date leads to the settings, where a new one revives it", %{
    conn: conn
  } do
    ends_at = DateTime.add(DateTime.utc_now(), -1, :hour)

    for status <- [:open, :finished] do
      event = event(%{status: status, ends_at: ends_at})
      {:ok, live, _html} = live(conn, ~p"/app/events/#{event.id}")

      assert live |> element("#reopen-event") |> render_click() =~ "end date has passed"
      # Not even its status changes yet, or its gains would start syncing again.
      assert Bingo.get_event!(event.id).status == status

      live |> form("#event-settings", form: %{ends_at: "2040-01-01T12:00"}) |> render_submit()
      if status == :finished, do: live |> element("#reopen-event") |> render_click()
      assert has_element?(live, "h1", "Running")
    end
  end

  test "registration can be opened and taken back until the event starts", %{conn: conn} do
    event = event(%{status: :draft, starts_at: DateTime.add(DateTime.utc_now(), 1, :day)})
    {:ok, live, _html} = live(conn, ~p"/app/events/#{event.id}")

    live |> element("button", "Open registration") |> render_click()
    assert live |> element("#return-to-draft") |> render_click() =~ "draft again"
    assert has_element?(live, "button", "Open registration")

    Bingo.update_event!(event, %{
      status: :open,
      starts_at: DateTime.add(DateTime.utc_now(), -1, :day)
    })

    assert render_hook(live, "return-to-draft", %{}) =~ "has not started"
    assert has_element?(live, "h1", "Running")
  end

  test "a stale page neither announces a draft nor claims to have reopened one", %{conn: conn} do
    open = event(%{status: :open, discord_channel_id: @channel_id})
    {:ok, live, _html} = live(conn, ~p"/app/events/#{open.id}")
    Bingo.update_event!(open, %{status: :draft})

    assert live |> element("button", "Post announcement") |> render_click() =~ "not open"
    assert render_hook(live, "reopen-event", %{}) =~ "not finished anymore"
    assert Bingo.get_event!(open.id).status == :draft
  end

  test "reopens an event finished after this page saw it run out of time", %{conn: conn} do
    event = event(%{status: :open, ends_at: DateTime.add(DateTime.utc_now(), -1, :hour)})
    {:ok, live, _html} = live(conn, ~p"/app/events/#{event.id}")
    ends_at = DateTime.add(DateTime.utc_now(), 7, :day)
    event |> Bingo.update_event!(%{ends_at: ends_at}) |> Bingo.finish_event!()

    assert live |> element("#reopen-event") |> render_click() =~ "open again"
    assert Bingo.get_event!(event.id).status == :open
  end
end
