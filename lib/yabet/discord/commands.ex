defmodule Yabet.Discord.Commands do
  @moduledoc """
  The slash commands the bot offers, and the dispatch from an invocation to its handler.

  Commands are registered per guild rather than globally. Guild commands appear
  the instant they are written, where a global command takes up to an hour to
  propagate -- which is a miserable feedback loop for something you only find out
  is wrong by trying it in Discord.

  `Yabet.Discord.Consumer` registers them on every `GUILD_AVAILABLE` (a server
  the bot was already in) and `GUILD_CREATE` (one that has just invited it), so the
  set Discord shows is whatever this module currently says, self-healing after a
  deploy that changed a description.

  ## Localization

  Descriptions are registered once, not per invocation, so `description_localizations`
  is the only way a French player sees French. The answers to a command are a
  different matter: those go through `Yabet.Discord.Locale`, which reads the
  locale Discord sends along with the interaction.
  """

  use Gettext, backend: YabetWeb.Gettext

  alias Yabet.Discord.Api
  alias Yabet.Discord.Commands.Register
  alias Yabet.Discord.Commands.Submit
  alias Yabet.Discord.Commands.Unregister
  alias Yabet.Discord.Invocation

  # https://discord.com/developers/docs/interactions/application-commands#application-command-object-application-command-option-type
  @string_option 3
  @user_option 6
  @attachment_option 11

  # Discord rejects a payload naming a locale it does not know, and its list is
  # not ours: it has no plain "en", and expects regional codes for several
  # languages. Anything we translate that is not in here is simply not sent.
  @discord_locales ~w(
    id da de en-GB en-US es-ES es-419 fr hr it lt hu nl no pl pt-BR ro fi
    sv-SE vi tr cs el bg ru uk hi th zh-CN ja zh-TW ko
  )

  @doc "The full command set, in Discord's application command format."
  @spec definitions() :: [map()]
  def definitions do
    [
      %{
        name: "register",
        description: dgettext("discord", "Enter an OSRS account into this server's bingo"),
        description_localizations:
          localized(fn ->
            dgettext("discord", "Enter an OSRS account into this server's bingo")
          end),
        options: [
          %{
            type: @string_option,
            name: "osrs_username",
            description: dgettext("discord", "The OSRS account name, as it appears in game"),
            description_localizations:
              localized(fn ->
                dgettext("discord", "The OSRS account name, as it appears in game")
              end),
            required: true
          },
          member_option()
        ]
      },
      %{
        name: "unregister",
        description: dgettext("discord", "Withdraw from this server's bingo"),
        description_localizations:
          localized(fn -> dgettext("discord", "Withdraw from this server's bingo") end),
        options: [member_option()]
      },
      %{
        name: "submit",
        description: dgettext("discord", "Send in a drop for the bingo"),
        description_localizations:
          localized(fn -> dgettext("discord", "Send in a drop for the bingo") end),
        options: [
          %{
            type: @attachment_option,
            name: "screenshot",
            description: dgettext("discord", "A screenshot showing the drop"),
            description_localizations:
              localized(fn -> dgettext("discord", "A screenshot showing the drop") end),
            required: true
          },
          %{
            type: @string_option,
            name: "note",
            description: dgettext("discord", "Anything the organisers should know"),
            description_localizations:
              localized(fn -> dgettext("discord", "Anything the organisers should know") end),
            max_length: Submit.note_limit(),
            required: false
          },
          member_option()
        ]
      }
    ]
  end

  @doc """
  Replaces the guild's command set with `definitions/0`.

  A bulk overwrite rather than a create per command, so a command that has been
  removed from the code disappears from Discord too.
  """
  @spec register_for_guild(Api.snowflake()) :: {:ok, term()} | {:error, term()}
  def register_for_guild(guild_id) do
    Api.bulk_overwrite_guild_commands(guild_id, definitions())
  end

  @doc "Runs the handler for an invocation. Returns the text to answer with."
  @spec handle(Invocation.t()) :: {:ok, String.t()} | {:error, String.t()}
  def handle(%Invocation{name: "register"} = invocation), do: Register.run(invocation)
  def handle(%Invocation{name: "unregister"} = invocation), do: Unregister.run(invocation)
  def handle(%Invocation{name: "submit"} = invocation), do: Submit.run(invocation)

  def handle(%Invocation{}) do
    {:error, dgettext("discord", "I do not know that command.")}
  end

  # A `USER` option rather than the free-text name a player would type: Discord
  # resolves it to an id, so nobody gets registered under a misspelling of
  # somebody else's handle, and a rename cannot break it.
  defp member_option do
    %{
      type: @user_option,
      name: "member",
      description: dgettext("discord", "Act on this member's behalf. Organisers only."),
      description_localizations:
        localized(fn ->
          dgettext("discord", "Act on this member's behalf. Organisers only.")
        end),
      required: false
    }
  end

  defp localized(render) do
    YabetWeb.Gettext
    |> Gettext.known_locales()
    |> Enum.filter(&(&1 in @discord_locales))
    |> Map.new(fn locale ->
      {locale, Gettext.with_locale(YabetWeb.Gettext, locale, render)}
    end)
  end
end
