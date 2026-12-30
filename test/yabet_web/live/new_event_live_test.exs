defmodule YabetWeb.NewEventLiveTest do
  use YabetWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Yabet.AccountsFixtures

  alias Yabet.Bingo

  setup %{conn: conn} do
    %{conn: sign_in(conn, bootstrap_admin())}
  end

  test "creates a draft from the dashboard, with dates in the browser's timezone", %{conn: conn} do
    {:ok, dashboard, _html} = live(conn, ~p"/app")

    {:ok, live, _html} =
      dashboard |> element("#new-event") |> render_click() |> follow_redirect(conn)

    render_hook(live, YabetWeb.BrowserTimezone.event(), %{"timezone" => "America/Toronto"})

    assert has_element?(
             live,
             ~s(#new-event input[name="form[max_accounts_per_participant]"][value="1"])
           )

    params = %{name: "Winter Bingo", starts_at: "2040-01-10T18:00", ends_at: "2040-01-20T18:00"}
    live |> form("#new-event", form: params) |> render_change()

    {:error, {:live_redirect, %{to: to}}} =
      live |> form("#new-event", form: params) |> render_submit()

    event = to |> Path.basename() |> Bingo.get_event!()
    assert event.name == "Winter Bingo"
    assert event.status == :draft
    assert event.max_accounts_per_participant == 1
    assert event.starts_at == ~U[2040-01-10 23:00:00.000000Z]

    {:ok, dashboard, _html} = live(conn, ~p"/app")
    assert has_element?(dashboard, "#upcoming", "Winter Bingo")
  end

  test "keeps what was typed and says what is wrong", %{conn: conn} do
    {:ok, live, _html} = live(conn, ~p"/app/events/new")

    params = %{name: "Backwards", starts_at: "2040-01-20T18:00", ends_at: "2040-01-10T18:00"}
    html = live |> form("#new-event", form: params) |> render_submit()

    assert html =~ "must be after the start"
    assert has_element?(live, ~s(#new-event input[name="form[name]"][value="Backwards"]))

    assert has_element?(
             live,
             ~s(#new-event input[name="form[starts_at]"][value="2040-01-20T18:00"])
           )
  end

  test "shows what a schedule comes down to while it is typed", %{conn: conn} do
    conn = put_connect_params(conn, %{"timezone" => "America/Toronto"})
    {:ok, live, _html} = live(conn, ~p"/app/events/new")
    # Shown before anything is turned on, as the teams' own channels go by it too.
    assert has_element?(live, "#board-update-schedule")
    refute has_element?(live, "#board-update-preview")

    params = %{
      name: "Scheduled",
      starts_at: "2040-01-10T18:00",
      ends_at: "2040-01-14T18:00",
      board_updates: true
    }

    live |> form("#new-event", form: params) |> render_change()
    # Blank: every 24 hours from the start.
    assert has_element?(live, "#board-update-preview", "Wed, Jan 11, 18:00 EST")

    assert has_element?(
             live,
             "#board-update-schedule option[value='America/Toronto'][selected]"
           )

    change = fn cron ->
      params = Map.put(params, :board_updates_cron, cron)
      live |> form("#new-event", form: params) |> render_change()
    end

    change.("0 9,21 * * *")

    assert has_element?(
             live,
             "#board-update-preview",
             "Tue, Jan 10, 21:00 EST / Wed, Jan 11, 09:00 EST / Wed, Jan 11, 21:00 EST"
           )

    change.("0 0 1 1 *")
    assert has_element?(live, "#board-update-preview", "Nothing is due")

    assert change.("0 9") =~ "must be a cron expression"
    refute has_element?(live, "#board-update-preview")
    assert change.("* 9 * * *") =~ "more than once an hour"

    change.("0 9 * * *")
    {:error, {:live_redirect, %{to: to}}} = live |> form("#new-event") |> render_submit()

    event = to |> Path.basename() |> Bingo.get_event!()
    assert event.board_updates_cron == "0 9 * * *"
    assert event.board_updates_timezone == "America/Toronto"
  end

  test "asks for the dates", %{conn: conn} do
    {:ok, live, _html} = live(conn, ~p"/app/events/new")

    assert live |> form("#new-event", form: %{name: "Undated"}) |> render_submit() =~
             "is required"
  end

  # After a reconnect the form is replayed before any hook has run.
  test "knows the timezone from the moment it connects", %{conn: conn} do
    conn = put_connect_params(conn, %{"timezone" => "America/Toronto"})
    {:ok, live, _html} = live(conn, ~p"/app/events/new")

    params = %{name: "Reconnected", starts_at: "2040-01-10T18:00", ends_at: "2040-01-20T18:00"}

    {:error, {:live_redirect, %{to: to}}} =
      live |> form("#new-event", form: params) |> render_submit()

    assert (to |> Path.basename() |> Bingo.get_event!()).starts_at ==
             ~U[2040-01-10 23:00:00.000000Z]
  end

  test "an unknown timezone falls back to UTC", %{conn: conn} do
    for timezone <- ["Middle/Earth", %{"a" => "b"}] do
      {:ok, live, _html} =
        conn |> put_connect_params(%{"timezone" => timezone}) |> live(~p"/app/events/new")

      assert render(live) =~ "Starts (UTC)"
    end
  end

  test "shows the prize pool the way the game writes it, as it is typed", %{conn: conn} do
    {:ok, live, _html} = live(conn, ~p"/app/events/new")
    refute has_element?(live, "#prize-pool-amount")

    for {typed, shown} <- [{"600000", "600K gp"}, {"30000000", "30M gp"}] do
      live |> form("#new-event", form: %{prize_pool: typed}) |> render_change()
      assert has_element?(live, "#prize-pool-amount", shown)
    end

    live |> form("#new-event", form: %{prize_pool: ""}) |> render_change()
    refute has_element?(live, "#prize-pool-amount")
  end

  test "says which date is missing, once, in plain words", %{conn: conn} do
    {:ok, live, _html} = live(conn, ~p"/app/events/new")

    html =
      live
      |> form("#new-event", form: %{name: "X", starts_at: "2040-01-10T18:00"})
      |> render_submit()

    refute html =~ "exactly"
    assert html |> String.split("is required") |> length() == 2
  end

  test "refuses ids that cannot be ones", %{conn: conn} do
    {:ok, live, _html} = live(conn, ~p"/app/events/new")

    params = %{
      name: "Bad ids",
      starts_at: "2040-01-10T18:00",
      ends_at: "2040-01-20T18:00",
      discord_guild_id: "my-server",
      discord_channel_id: "123",
      wom_competition_id: "0"
    }

    html = live |> form("#new-event", form: params) |> render_submit()

    assert html |> String.split("must be a Discord ID") |> length() == 3
    assert html =~ "must be greater than or equal to 1"
    refute Enum.any?(Bingo.list_events!(), &(&1.name == "Bad ids"))
  end
end
