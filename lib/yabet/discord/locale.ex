defmodule Yabet.Discord.Locale do
  @moduledoc """
  Answers a slash command in the language the player's Discord client is set to.

  Discord sends the invoker's locale on every interaction, which is the only
  locale signal the bot has: there is no session and no account to read a
  preference from. A locale we do not translate falls back to the default rather
  than failing, and a regional variant collapses to its language, so `fr-CA` and
  `fr` both get French.
  """

  @spec put(String.t() | nil) :: String.t()
  def put(discord_locale) do
    locale = resolve(discord_locale)
    Gettext.put_locale(YabetWeb.Gettext, locale)
    locale
  end

  @spec resolve(String.t() | nil) :: String.t()
  def resolve(nil), do: default()

  def resolve(discord_locale) when is_binary(discord_locale) do
    language = discord_locale |> String.split("-") |> hd()

    if language in Gettext.known_locales(YabetWeb.Gettext), do: language, else: default()
  end

  defp default do
    :yabet
    |> Application.get_env(YabetWeb.Gettext, [])
    |> Keyword.get(:default_locale, "en")
  end
end
