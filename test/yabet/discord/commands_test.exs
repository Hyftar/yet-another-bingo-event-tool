defmodule Yabet.Discord.CommandsTest do
  use ExUnit.Case, async: true

  alias Yabet.Discord.Commands

  import Yabet.DiscordFixtures

  # https://discord.com/developers/docs/interactions/application-commands
  @name_pattern ~r/\A[-_\p{L}\p{N}]{1,32}\z/u

  describe "definitions/0" do
    test "meet Discord's limits on names and descriptions" do
      for command <- Commands.definitions() do
        assert command.name =~ @name_pattern
        assert command.name == String.downcase(command.name)
        assert String.length(command.description) in 1..100

        for option <- command.options do
          assert option.name =~ @name_pattern
          assert option.name == String.downcase(option.name)
          assert String.length(option.description) in 1..100
        end
      end
    end

    test "put required options before optional ones, which Discord insists on" do
      for command <- Commands.definitions() do
        required = Enum.map(command.options, &Map.get(&1, :required, false))

        # A stable sort putting `true` first leaves an already correct list alone.
        assert required == Enum.sort_by(required, &(not &1))
      end
    end

    test "only offer localizations in locales Discord knows" do
      for command <- Commands.definitions(),
          {locale, text} <- command.description_localizations do
        assert locale == "fr"
        assert is_binary(text)
      end
    end
  end

  describe "handle/1" do
    test "says so for a command it does not know" do
      assert {:error, message} = Commands.handle(invocation(%{name: "nonsense"}))
      assert message =~ "do not know that command"
    end
  end
end
