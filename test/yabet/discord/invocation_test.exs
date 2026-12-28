defmodule Yabet.Discord.InvocationTest do
  use ExUnit.Case, async: true

  alias Yabet.Discord.Invocation

  import Yabet.DiscordFixtures

  describe "from_gateway/1" do
    test "flattens the parts a handler needs" do
      assert {:ok, invocation} = Invocation.from_gateway(gateway_interaction())

      assert invocation.name == "register"
      assert invocation.guild_id == guild_id()
      assert invocation.channel_id == channel_id()
      assert invocation.caller_id == caller_id()
      assert invocation.locale == "en-US"
      assert Invocation.option(invocation, "osrs_username") == "Zezima"
    end

    test "prefers the display name Discord has been moving everyone to" do
      assert {:ok, invocation} = Invocation.from_gateway(gateway_interaction())
      assert invocation.caller_name == "Player One"
    end

    test "keeps snowflakes as strings, since that is how they are stored" do
      assert {:ok, invocation} = Invocation.from_gateway(gateway_interaction())

      assert is_binary(invocation.caller_id)
      assert is_binary(invocation.guild_id)
    end

    test "resolves a member option to an id and a name" do
      target_id = "810000000000000000"

      interaction =
        gateway_interaction(%{
          data: %{
            id: "110000000000000000",
            name: "unregister",
            type: 1,
            options: [%{name: "member", type: 6, value: target_id}],
            # Nostrum leaves the keys of the resolved maps as the gateway sent
            # them, which is an integer snowflake.
            resolved: %{
              users: %{
                String.to_integer(target_id) => %{
                  id: target_id,
                  username: "someone",
                  global_name: "Someone Else"
                }
              }
            }
          }
        })

      assert {:ok, invocation} = Invocation.from_gateway(interaction)
      assert Invocation.user_option(invocation, "member") == {target_id, "Someone Else"}
    end

    test "resolves an attachment option to its file" do
      id = "120000000000000000"
      url = "https://cdn.discordapp.com/attachments/1/2/drop.png"

      interaction =
        gateway_interaction(%{
          data: %{
            id: "110000000000000000",
            name: "submit",
            type: 1,
            options: [%{name: "screenshot", type: 11, value: id}],
            resolved: %{
              attachments: %{
                String.to_integer(id) => %{id: id, filename: "drop.png", size: 10, url: url}
              }
            }
          }
        })

      assert {:ok, invocation} = Invocation.from_gateway(interaction)
      assert Invocation.attachment_option(invocation, "screenshot") == %{url: url, size: 10}
      assert Invocation.attachment_option(invocation, "nothing") == nil
    end

    test "returns nil for an option that was not supplied" do
      assert {:ok, invocation} = Invocation.from_gateway(gateway_interaction())

      assert Invocation.option(invocation, "member") == nil
      assert Invocation.user_option(invocation, "member") == nil
    end
  end
end
