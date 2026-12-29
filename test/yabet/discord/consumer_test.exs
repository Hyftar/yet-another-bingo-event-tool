defmodule Yabet.Discord.ConsumerTest do
  # The Req.Test stub for WOM is registered globally, so these run serially.
  use Yabet.DataCase, async: false

  alias Yabet.Discord.Api.Stub
  alias Yabet.Discord.Commands
  alias Yabet.Discord.Consumer
  alias Yabet.WOM.Client

  import Yabet.DiscordFixtures
  import Yabet.Fixtures

  setup do
    Stub.setup()

    event(%{status: :open, discord_guild_id: guild_id(), discord_channel_id: channel_id()})

    :ok
  end

  describe "INTERACTION_CREATE" do
    test "acknowledges first, then replaces the placeholder with the answer" do
      Req.Test.stub(Client, fn conn ->
        body =
          if String.ends_with?(conn.request_path, "/names"), do: [], else: wom_player_details()

        Req.Test.json(conn, body)
      end)

      assert :ok = Consumer.handle_event({:INTERACTION_CREATE, gateway_interaction(), nil})

      # The three second deadline is why this has to come first, before any of
      # the Wise Old Man work. The flag is what hides the answer from everybody else.
      assert_received {:discord, :create_interaction_response,
                       [_source, %{type: 5, data: %{flags: 64}}]}

      assert_received {:discord, :edit_interaction_response, [_source, %{content: content}]}
      assert content == "`Zezima` was registered for <@#{caller_id()}>"
    end

    test "answers a refusal the same way it answers a confirmation" do
      Req.Test.stub(Client, fn conn ->
        Req.Test.json(Plug.Conn.put_status(conn, 404), %{"message" => "Player not found."})
      end)

      assert :ok = Consumer.handle_event({:INTERACTION_CREATE, gateway_interaction(), nil})

      assert_received {:discord, :edit_interaction_response, [_source, %{content: content}]}
      assert content =~ "never heard of"
    end

    test "ignores an interaction that is not a slash command" do
      assert :ok =
               Consumer.handle_event(
                 {:INTERACTION_CREATE, %Nostrum.Struct.Interaction{type: 1}, nil}
               )

      refute_received {:discord, :create_interaction_response, _}
    end
  end

  describe "GUILD_AVAILABLE" do
    test "overwrites the guild's command set, so a deploy needs no extra step" do
      assert :ok = Consumer.handle_event({:GUILD_AVAILABLE, %{id: 600_000}, nil})

      assert_received {:discord, :bulk_overwrite_guild_commands, [600_000, commands]}
      assert Enum.map(commands, & &1.name) == ["register", "unregister", "submit"]
      assert commands == Commands.definitions()
    end
  end

  describe "GUILD_CREATE" do
    test "registers the commands in a server that invites the bot while it is connected" do
      assert :ok = Consumer.handle_event({:GUILD_CREATE, %{id: 600_000}, nil})

      assert_received {:discord, :bulk_overwrite_guild_commands, [600_000, commands]}
      assert commands == Commands.definitions()
    end
  end
end
