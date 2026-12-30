defmodule YabetWeb.TeamSettingsLiveTest do
  use YabetWeb.ConnCase, async: true
  use Oban.Testing, repo: Yabet.Repo

  alias Yabet.Bingo
  alias Yabet.Discord.Api.Stub
  alias Yabet.Workers.CreateTeamChannelWorker
  alias Yabet.Workers.SyncChannelAccessWorker

  import Phoenix.LiveViewTest
  import Yabet.AccountsFixtures
  import Yabet.DiscordFixtures
  import Yabet.Fixtures

  @created "710000000000000000"

  setup %{conn: conn} do
    Stub.setup()

    event =
      event(%{
        status: :open,
        discord_guild_id: guild_id(),
        starts_at: DateTime.add(DateTime.utc_now(), 1, :day)
      })

    %{conn: sign_in(conn, bootstrap_admin()), event: event, team: team(event)}
  end

  defp open_teams(conn, event) do
    {:ok, live, _html} = live(conn, ~p"/app/events/#{event.id}")
    live |> element("button[phx-value-tab=teams]") |> render_click()
    live
  end

  defp open_settings(conn, event, team) do
    live = open_teams(conn, event)
    live |> element("#configure-team-#{team.id}") |> render_click()
    live
  end

  defp settings(live, team, params) do
    form(live, "#team-settings-form-#{team.id}", team_settings: params)
  end

  defp channel_input(team, value) do
    "#team-settings-form-#{team.id} input[name='team_settings[discord_channel_id]'][value='#{value}']"
  end

  test "channels are created for the teams without one", %{conn: conn, event: event, team: team} do
    team(event, %{discord_channel_id: channel_id()})
    live = open_teams(conn, event)

    assert live |> element("#create-channels") |> render_click() =~ "for 1 team"
    assert [%{args: args}] = all_enqueued(worker: CreateTeamChannelWorker)
    assert args == %{"team_id" => team.id}
  end

  test "creating them takes a server", %{conn: conn} do
    event = event()
    team(event)
    live = open_teams(conn, event)
    assert has_element?(live, "#create-channels[disabled]")
    assert has_element?(live, "#channels-hint", "server ID")
  end

  test "the ID of a created channel is filled in, next to what is typed", context do
    %{conn: conn, event: event, team: team} = context
    live = open_settings(conn, event, team)
    live |> settings(team, %{board_updates_cron: "0 9 * * *"}) |> render_change()
    live |> element("#create-channel-#{team.id}") |> render_click()

    assert :ok = perform_job(CreateTeamChannelWorker, %{team_id: team.id})
    send(live.pid, :reload_roster)

    assert has_element?(live, channel_input(team, @created))

    assert has_element?(
             live,
             "input[name='team_settings[board_updates_cron]'][value='0 9 * * *']"
           )

    assert has_element?(live, "#team-channel-#{team.id}[href$='#{guild_id()}/#{@created}']")

    live |> settings(team, %{}) |> render_submit()

    assert %{discord_channel_id: @created, board_updates_cron: "0 9 * * *"} =
             Bingo.get_team!(team.id)
  end

  test "settings are saved, and can be put back", %{conn: conn, event: event, team: team} do
    live = open_settings(conn, event, team)

    # Follows the event until it has an expression of its own.
    assert has_element?(live, "#team-#{team.id}-preview", "Next")

    assert live |> settings(team, %{board_updates_cron: "0 9"}) |> render_change() =~
             "must be a cron"

    assert live |> settings(team, %{discord_channel_id: "here"}) |> render_submit() =~
             "Discord ID"

    params = %{discord_channel_id: channel_id(), board_updates_cron: "", board_updates: false}
    live |> settings(team, params) |> render_submit()
    refute has_element?(live, "#team-settings-#{team.id}")

    assert %{board_updates: false, board_updates_timezone: nil} = saved = Bingo.get_team!(team.id)
    assert saved.discord_channel_id == channel_id()

    assert has_element?(live, "#teams-undo", "Changed the settings")
    live |> element("#undo-teams") |> render_click()
    assert %{board_updates: true, discord_channel_id: nil} = Bingo.get_team!(team.id)
  end

  test "an open form follows what is saved elsewhere, other than what was edited", context do
    %{conn: conn, event: event, team: team} = context
    schedule = %{board_updates_cron: "0 9 * * *", board_updates_timezone: "Etc/UTC"}
    live = open_settings(conn, event, team)
    live |> settings(team, schedule) |> render_submit()
    live |> element("#configure-team-#{team.id}") |> render_click()
    live |> settings(team, %{discord_channel_id: channel_id()}) |> render_change()

    live |> element("#undo-teams") |> render_click()
    refute has_element?(live, "input[name='team_settings[board_updates_cron]'][value]")
    assert has_element?(live, channel_input(team, channel_id()))

    # Typing it again is a change once more, rather than what the form thinks is saved.
    live |> settings(team, schedule) |> render_submit()
    assert Bingo.get_team!(team.id).board_updates_cron == "0 9 * * *"
  end

  test "a created channel can be set up again and deleted", context do
    %{conn: conn, event: event, team: team} = context
    Bingo.connect_team_channel!(team, @created)
    player(event, team)
    live = open_settings(conn, event, team)

    assert live |> element("#set-up-channel-#{team.id}") |> render_click() =~ "Adding the players"
    assert [_player | _rest] = all_enqueued(worker: SyncChannelAccessWorker)

    Stub.answer(:get_channel, {:ok, %{last_message_id: 9}})
    assert live |> element("#delete-channel-#{team.id}") |> render_click() =~ "was not deleted"

    Stub.answer(:get_channel, {:ok, %{last_message_id: nil}})
    live |> element("#delete-channel-#{team.id}") |> render_click()
    assert_received {:discord, :delete_channel, [_id]}
    assert Bingo.get_team!(team.id).discord_channel_id == nil
    assert has_element?(live, "#create-channel-#{team.id}")
  end

  defp player(event, team), do: participant(event, %{team_id: team.id})

  test "a channel that was typed in is not one to delete", %{conn: conn, event: event} do
    typed = team(event, %{discord_channel_id: channel_id()})
    live = open_settings(conn, event, typed)
    refute has_element?(live, "#delete-channel-#{typed.id}")

    render_click(live, "delete-channel", %{team: "#{typed.id}"})
    refute_received {:discord, :delete_channel, _}
  end

  test "says what Discord would not do", %{conn: conn, event: event, team: team} do
    live = open_teams(conn, event)
    Stub.answer(:create_channel, {:error, %{status_code: 403}})
    assert {:cancel, _reason} = perform_job(CreateTeamChannelWorker, %{team_id: team.id})
    assert render(live) =~ "Manage Roles"
  end
end
