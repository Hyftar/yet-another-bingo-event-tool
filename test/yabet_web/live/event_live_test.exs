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
      assert html =~ "Board editor"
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

      assert live |> element("button", "Settings") |> render_click() =~ "Wise Old Man"
    end

    test "an unknown event sends you back to the dashboard", %{conn: conn} do
      assert {:error, {:live_redirect, %{to: "/app"}}} =
               live(conn, ~p"/app/events/#{Ash.UUID.generate()}")
    end

    test "so does a path segment that is not an id at all", %{conn: conn} do
      assert {:error, {:live_redirect, %{to: "/app"}}} = live(conn, ~p"/app/events/nope")
    end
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

  describe "the Discord settings form" do
    setup %{conn: conn} do
      open = event(%{status: :open})
      {:ok, live, _html} = live(conn, ~p"/app/events/#{open.id}")

      live |> element("button", "Settings") |> render_click()

      %{live: live, event: open}
    end

    test "saves the ids the bot needs", %{live: live, event: event} do
      html =
        live
        |> form("#discord-settings",
          form: %{discord_guild_id: @guild_id, discord_channel_id: @channel_id}
        )
        |> render_submit()

      assert html =~ "Discord settings saved"

      saved = Bingo.get_event!(event.id)
      assert saved.discord_guild_id == @guild_id
      assert saved.discord_channel_id == @channel_id
    end

    test "saves a closing date and a prize pool", %{live: live, event: event} do
      live
      |> form("#discord-settings",
        form: %{registration_closes_at: "2026-08-29T20:30", prize_pool: "50000000"}
      )
      |> render_submit()

      saved = Bingo.get_event!(event.id)

      # The browser leaves the seconds off a `datetime-local` value, which does
      # not parse as a timestamp until they are put back.
      assert saved.registration_closes_at == ~U[2026-08-29 20:30:00.000000Z]
      assert saved.prize_pool == 50_000_000
    end

    # A cleared input posts `""`, not nothing, and `""` is not a number.
    test "clearing a field empties it rather than erroring", %{conn: conn} do
      open = event(%{status: :open, prize_pool: 50_000_000})

      {:ok, live, _html} = live(conn, ~p"/app/events/#{open.id}")
      live |> element("button", "Settings") |> render_click()

      live |> form("#discord-settings", form: %{prize_pool: ""}) |> render_submit()

      assert Bingo.get_event!(open.id).prize_pool == nil
    end

    test "shows an error rather than saving a channel id that is too long", %{live: live} do
      html =
        live
        |> form("#discord-settings", form: %{discord_channel_id: String.duplicate("9", 64)})
        |> render_submit()

      refute html =~ "Discord settings saved"
    end
  end
end
