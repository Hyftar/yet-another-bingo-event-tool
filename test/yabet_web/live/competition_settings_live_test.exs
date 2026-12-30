defmodule YabetWeb.CompetitionSettingsLiveTest do
  use YabetWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Yabet.AccountsFixtures
  import Yabet.Fixtures

  alias Yabet.Bingo
  alias Yabet.Bingo.CompetitionCode

  # Not the example that the empty fields show.
  @code "135-246-357"
  @remove ~s(input[type="checkbox"][name="form[remove_wom_verification_code]"])

  setup %{conn: conn} do
    %{conn: sign_in(conn, bootstrap_admin()), event: event(%{wom_competition_id: 12_345})}
  end

  defp settings(conn, event) do
    {:ok, live, _html} = live(conn, ~p"/app/events/#{event.id}")
    live |> element("button[phx-value-tab=settings]") |> render_click()
    live
  end

  defp save(live, params), do: live |> form("#event-settings", form: params) |> render_submit()
  defp code(event), do: event.id |> Bingo.get_event!() |> CompetitionCode.fetch()

  test "a code is saved, and from then on only said to be there", %{conn: conn, event: event} do
    live = settings(conn, event)
    assert has_element?(live, "#wom-code-status", "Not set")
    refute has_element?(live, @remove)

    refute save(live, %{wom_verification_code: @code}) =~ @code
    assert code(event) == {:ok, @code}
    assert has_element?(live, "#wom-code-status", "Saved")
    assert has_element?(live, @remove)

    refute conn |> settings(event) |> render() =~ @code
  end

  test "saving the rest of the form keeps it, until it is removed", %{conn: conn, event: event} do
    live = settings(conn, event)
    save(live, %{wom_verification_code: @code})

    save(live, %{name: "Renamed", wom_verification_code: ""})
    assert Bingo.get_event!(event.id).name == "Renamed"
    assert code(event) == {:ok, @code}

    save(live, %{remove_wom_verification_code: "true"})
    assert code(event) == {:error, :no_code}
    assert has_element?(live, "#wom-code-status", "Not set")
    refute has_element?(live, @remove)
  end

  test "is left out of the logged params" do
    params = %{"form" => %{"name" => "Bingo", "wom_verification_code" => @code}}
    filtered = Phoenix.Logger.filter_values(params)

    assert filtered["form"]["name"] == "Bingo"
    refute inspect(filtered) =~ @code

    assert Phoenix.Logger.filter_values(%{"_csrf_token" => "x"}) == %{
             "_csrf_token" => "[FILTERED]"
           }
  end

  test "is left out of what a crash report shows of the form" do
    message = %Phoenix.Socket.Message{
      topic: "lv:1",
      event: "event",
      payload: %{"value" => URI.encode_query(%{"form[wom_verification_code]" => @code})}
    }

    refute inspect(message) =~ @code
  end
end
