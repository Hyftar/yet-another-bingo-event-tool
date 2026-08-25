defmodule Yabet.Discord.Commands.UnregisterTest do
  # The Req.Test stub for WOM is registered globally, so these run serially.
  use Yabet.DataCase, async: false

  alias Yabet.Bingo
  alias Yabet.Discord.Api.Stub
  alias Yabet.Discord.Commands.Unregister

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

  defp registered(event, discord_user_id) do
    participant = participant(event, %{discord_user_id: discord_user_id})
    account = account(%{display_name: "Zezima"})
    {:ok, _} = Bingo.register_account(participant.id, account.id)

    participant
  end

  defp unregister(attrs \\ %{}) do
    Unregister.run(invocation(Map.merge(%{name: "unregister"}, attrs)))
  end

  describe "run/1" do
    test "withdraws the caller and names the accounts it released", %{event: event} do
      registered(event, caller_id())

      assert {:ok, message} = unregister()

      assert message =~ "<@#{caller_id()}> was withdrawn"
      assert message =~ "`Zezima`"
    end

    test "releases the accounts so they can be registered again", %{event: event} do
      participant = registered(event, caller_id())

      assert {:ok, _} = unregister()

      assert Ash.load!(participant, :account_count).account_count == 0
      assert Ash.reload!(participant).status == :withdrawn
    end

    test "says so when the caller was never registered" do
      assert {:error, message} = unregister()
      assert message =~ "is not registered"
    end

    test "refuses once registration has closed", %{event: event} do
      registered(event, caller_id())

      {:ok, _} =
        Bingo.update_event(event, %{registration_closes_at: ~U[2020-01-01 00:00:00.000000Z]})

      assert {:error, message} = unregister()
      assert message =~ "cannot withdraw yourself"
    end
  end

  describe "acting on somebody else's behalf" do
    setup %{event: event} do
      registered(event, @other_id)

      %{
        on_behalf: %{
          options: %{"member" => @other_id},
          resolved_users: %{@other_id => "Someone Else"}
        }
      }
    end

    test "is refused without Manage Guild", %{on_behalf: attrs} do
      Stub.permissions([])

      assert {:error, message} = unregister(attrs)
      assert message =~ "Only organisers"
    end

    test "withdraws the named member for an organiser", %{on_behalf: attrs} do
      Stub.permissions([:manage_guild])

      assert {:ok, message} = unregister(attrs)
      assert message =~ "<@#{@other_id}> was withdrawn"
    end

    test "lets an organiser withdraw somebody mid-event", %{event: event, on_behalf: attrs} do
      Stub.permissions([:manage_guild])

      {:ok, _} =
        Bingo.update_event(event, %{registration_closes_at: ~U[2020-01-01 00:00:00.000000Z]})

      assert {:ok, _message} = unregister(attrs)
    end
  end
end
