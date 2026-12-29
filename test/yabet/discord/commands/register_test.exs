defmodule Yabet.Discord.Commands.RegisterTest do
  # The Req.Test stub for WOM is registered globally, so these run serially.
  use Yabet.DataCase, async: false
  use Oban.Testing, repo: Yabet.Repo

  alias Yabet.Bingo
  alias Yabet.Discord.Api.Stub
  alias Yabet.Discord.Commands.Register
  alias Yabet.WOM.Client

  import ExUnit.CaptureLog
  import Yabet.DiscordFixtures
  import Yabet.Fixtures

  @other_id "820000000000000000"

  setup do
    Stub.setup()

    event =
      event(%{
        status: :open,
        discord_guild_id: guild_id(),
        discord_channel_id: channel_id()
      })

    %{event: event}
  end

  defp stub_wom(responses) do
    Req.Test.stub(Client, fn conn ->
      {status, body} =
        Enum.find_value(responses, {404, %{"message" => "not stubbed"}}, fn
          {{method, suffix}, response} ->
            if conn.method == method and String.ends_with?(conn.request_path, suffix) do
              response
            end
        end)

      Req.Test.json(Plug.Conn.put_status(conn, status), body)
    end)
  end

  defp stub_zezima do
    stub_wom(%{
      {"GET", "/players/Zezima"} => {200, wom_player_details()},
      {"GET", "/players/zezima/names"} => {200, []}
    })
  end

  defp register(attrs \\ %{}) do
    Register.run(invocation(Map.merge(%{options: %{"osrs_username" => "Zezima"}}, attrs)))
  end

  describe "run/1" do
    test "registers the caller's account and says whose it is" do
      stub_zezima()

      assert {:ok, message} = register()

      # The name WOM holds, not the one that was typed, so a player can see the
      # right account was found.
      assert message == "`Zezima` was registered for <@#{caller_id()}>"
    end

    test "creates the participant on first registration", %{event: event} do
      stub_zezima()

      assert {:ok, _} = register()
      assert {:ok, participant} = Bingo.find_participant(event.id, caller_id())

      assert participant.status == :active
      assert participant.discord_username == "player"
      assert_enqueued(worker: Yabet.Workers.RefreshAccountWorker)
      assert Ash.load!(participant, :account_count).account_count == 1
    end

    test "refuses a name Wise Old Man cannot find, and creates nothing", %{event: event} do
      stub_wom(%{
        {"GET", "/players/Zezima"} => {404, %{"message" => "Player not found."}},
        {"POST", "/players/Zezima"} => {404, %{"message" => "Player not found."}}
      })

      assert {:error, message} = register()
      assert message =~ "never heard of"
      assert {:ok, nil} = Bingo.find_participant(event.id, caller_id())
    end

    test "logs why Wise Old Man could not be used" do
      stub_wom(%{{"GET", "/players/Zezima"} => {403, %{"message" => "Invalid API Key."}}})

      log =
        capture_log(fn ->
          assert {:error, message} = register()
          assert message =~ "did not answer"
        end)

      assert log =~ "403"
      assert log =~ "Invalid API Key."
    end

    test "refuses an account already playing for somebody else", %{event: event} do
      stub_zezima()

      other = participant(event, %{discord_user_id: @other_id})
      {:ok, account} = Yabet.Osrs.register_from_wom("Zezima")
      {:ok, _} = Bingo.register_account(other.id, account.id)

      assert {:error, message} = register()
      assert message =~ "already playing for somebody else"
      assert {:ok, nil} = Bingo.find_participant(event.id, caller_id())
    end

    test "refuses a second account when the event allows one" do
      stub_wom(%{
        {"GET", "/players/Zezima"} => {200, wom_player_details()},
        {"GET", "/players/zezima/names"} => {200, []},
        {"GET", "/players/Durial"} =>
          {200,
           wom_player_details(%{"id" => 2, "username" => "durial", "displayName" => "Durial"})},
        {"GET", "/players/durial/names"} => {200, []}
      })

      assert {:ok, _} = register()

      assert {:error, message} = register(%{options: %{"osrs_username" => "Durial"}})
      assert message =~ "one per player"
    end

    test "says the same account is already theirs" do
      stub_zezima()

      assert {:ok, _} = register()
      assert {:error, message} = register()
      assert message =~ "already registered for"
    end

    test "refuses once registration has closed", %{event: event} do
      stub_zezima()

      {:ok, _} =
        Bingo.update_event(event, %{registration_closes_at: ~U[2020-01-01 00:00:00.000000Z]})

      assert {:error, message} = register()
      assert message =~ "closed"
    end
  end

  describe "acting on somebody else's behalf" do
    setup do
      %{
        on_behalf: %{
          options: %{"osrs_username" => "Zezima", "member" => @other_id},
          resolved_users: %{@other_id => "Someone Else"}
        }
      }
    end

    test "is refused without Manage Guild", %{on_behalf: attrs} do
      stub_zezima()
      Stub.permissions([])

      assert {:error, message} = register(attrs)
      assert message =~ "Only organisers"
    end

    test "registers the named member for an organiser", %{event: event, on_behalf: attrs} do
      stub_zezima()
      Stub.permissions([:manage_guild])

      assert {:ok, message} = register(attrs)
      assert message == "`Zezima` was registered for <@#{@other_id}>"

      assert {:ok, participant} = Bingo.find_participant(event.id, @other_id)
      assert participant.discord_username == "Someone Else"
    end

    test "lets an organiser register after registration has closed", %{
      event: event,
      on_behalf: attrs
    } do
      stub_zezima()
      Stub.permissions([:manage_guild])

      {:ok, _} =
        Bingo.update_event(event, %{registration_closes_at: ~U[2020-01-01 00:00:00.000000Z]})

      assert {:ok, _message} = register(attrs)
    end
  end

  describe "finding the event" do
    test "says so when the server is running no bingo" do
      assert {:error, message} = register(%{guild_id: "999999999999999999"})
      assert message =~ "No bingo"
    end

    test "refuses to guess between two live bingos" do
      event(%{status: :open, discord_guild_id: guild_id(), name: "Second bingo"})

      assert {:error, message} = register()
      assert message =~ "More than one bingo"
    end
  end
end
