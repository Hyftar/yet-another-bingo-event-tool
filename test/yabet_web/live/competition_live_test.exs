defmodule YabetWeb.CompetitionLiveTest do
  # The WOM stub is global, so these run serially.
  use YabetWeb.ConnCase, async: false
  use Oban.Testing, repo: Yabet.Repo

  import Phoenix.LiveViewTest
  import Yabet.AccountsFixtures
  import Yabet.Fixtures

  alias Yabet.Bingo
  alias Yabet.Bingo.CompetitionCode
  alias Yabet.WomCompetitionStub, as: Wom
  alias Yabet.Workers.CreateCompetitionWorker

  @group 139
  @group_code "999-888-777"

  setup %{conn: conn} do
    event = event()
    player_with_stats(event, %{}, %{team_id: team(event).id})
    %{conn: sign_in(conn, bootstrap_admin()), event: event}
  end

  defp settings(conn, event) do
    {:ok, live, _html} = live(conn, ~p"/app/events/#{event.id}")
    live |> element("button[phx-value-tab=settings]") |> render_click()
    live
  end

  defp save(live, params), do: live |> form("#event-settings", form: params) |> render_submit()

  defp create(live, event) do
    live |> element("#create-competition") |> render_click()
    result = perform_job(CreateCompetitionWorker, %{event_id: event.id})
    send(live.pid, :reload_roster)
    result
  end

  test "is created under the clan in the settings, and deleted again", context do
    %{conn: conn, event: event} = context
    wom = Wom.setup(groups: [{@group, @group_code}])
    live = settings(conn, event)

    save(live, %{wom_group_id: @group})
    assert has_element?(live, "#create-competition[disabled]")
    assert has_element?(live, "#competition-hint", "takes the verification code")

    refute save(live, %{wom_group_verification_code: @group_code}) =~ @group_code
    assert has_element?(live, "#competition-hint", "under clan #{@group}")

    assert :ok = create(live, event)
    assert Wom.competition(wom)["groupId"] == @group
    assert has_element?(live, "#competition-link[href$='/#{Wom.id()}']")
    refute render(live) =~ @group_code
    refute has_element?(live, "#create-competition")

    # The form has caught up, so saving it changes nothing about the competition.
    assert has_element?(live, "input[name='form[wom_competition_id]'][value='#{Wom.id()}']")
    save(live, %{name: "Renamed"})
    assert Bingo.get_event!(event.id).wom_competition_id == Wom.id()

    live |> element("#delete-competition") |> render_click()
    send(live.pid, :reload_roster)
    assert Wom.competition(wom) == nil
    assert has_element?(live, "#create-competition")
  end

  test "what is being typed stays, and saving that keeps the new competition", context do
    %{conn: conn, event: event} = context
    Wom.setup()
    live = settings(conn, event)
    live |> form("#event-settings", form: %{name: "Half typed"}) |> render_change()

    assert :ok = create(live, event)
    assert has_element?(live, "#competition-link")
    assert has_element?(live, "input[name='form[name]'][value='Half typed']")

    save(live, %{name: "Typed"})
    assert %{name: "Typed", wom_competition_id: id} = saved = Bingo.get_event!(event.id)
    assert id == Wom.id()
    assert CompetitionCode.fetch(saved) == {:ok, Wom.code()}
  end

  test "says right away what is missing", %{conn: conn} do
    Wom.setup()
    empty = event()
    live = settings(conn, empty)
    assert live |> element("#create-competition") |> render_click() =~ "without players"
    refute_enqueued(worker: CreateCompetitionWorker)
  end

  test "says on every tab what went wrong afterwards", %{conn: conn, event: event} do
    refusal = %{"code" => "OPTED_OUT_PARTICIPANTS_FOUND", "data" => ["Zezima"]}
    Wom.fail(Wom.setup(), "POST", {403, refusal})
    live = settings(conn, event)

    assert {:cancel, _reason} = create(live, event)
    assert has_element?(live, "#competition-problem", "Zezima")

    live |> element("button[phx-value-tab=board]") |> render_click()
    assert has_element?(live, "#competition-problem", "Zezima")

    # Filling in another competition is an answer to it, also once that is taken out again.
    live |> element("button[phx-value-tab=settings]") |> render_click()
    save(live, %{wom_competition_id: 77})
    refute has_element?(live, "#competition-problem")
    save(live, %{wom_competition_id: ""})
    refute has_element?(live, "#competition-problem")
  end

  test "one that was typed in cannot be deleted from here", %{conn: conn} do
    Wom.setup()
    typed = event(%{wom_competition_id: 77})
    live = settings(conn, typed)
    refute has_element?(live, "#delete-competition")
    refute has_element?(live, "#create-competition")

    render_click(live, "delete-competition")
    refute_received {:wom, "DELETE", _path, _body}
  end

  test "the clan's code is left out of logs, and blank keeps it", %{conn: conn, event: event} do
    params = %{"form" => %{"wom_group_verification_code" => @group_code}}
    refute inspect(Phoenix.Logger.filter_values(params)) =~ @group_code

    message = %Phoenix.Socket.Message{
      topic: "lv:1",
      event: "event",
      payload: %{
        "value" => URI.encode_query(%{"form[wom_group_verification_code]" => @group_code})
      }
    }

    refute inspect(message) =~ @group_code

    live = settings(conn, event)
    save(live, %{wom_group_verification_code: @group_code})
    save(live, %{wom_group_verification_code: ""})
    assert CompetitionCode.fetch_group(Bingo.get_event!(event.id)) == {:ok, @group_code}

    save(live, %{remove_wom_group_verification_code: "true"})
    assert CompetitionCode.fetch_group(Bingo.get_event!(event.id)) == {:error, :no_code}
  end
end
