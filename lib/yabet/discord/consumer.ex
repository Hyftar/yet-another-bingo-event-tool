defmodule Yabet.Discord.Consumer do
  @moduledoc """
  Receives gateway events and answers slash commands.

  Nostrum runs `handle_event/1` in a fresh task per event, so the database and
  Wise Old Man work a command does here blocks nothing else.

  ## Deferring first

  Discord drops an interaction that is not acknowledged within three seconds, and
  registering an account means a round trip to Wise Old Man, which is regularly
  slower than that. So the interaction is acknowledged immediately with a
  deferred response and the real answer replaces the placeholder once it exists.
  Everything goes through the same path, including `/unregister`, which would
  usually be fast enough: one path is easier to reason about than two, and a
  slow database would otherwise turn a rare hiccup into a dropped command.

  ## Commands are registered on every connect, and on joining a server

  `GUILD_AVAILABLE` fires for each server the bot is in whenever it connects, so
  overwriting the guild's command set there means Discord always shows whatever
  `Yabet.Discord.Commands` currently defines, with no deploy step to forget.

  A server that invites the bot while it is already connected arrives as
  `GUILD_CREATE` instead, and needs its commands just the same.
  """

  use Nostrum.Consumer

  alias Yabet.Discord.Api
  alias Yabet.Discord.Commands
  alias Yabet.Discord.Invocation
  alias Yabet.Discord.Locale
  alias Yabet.Discord.Response

  require Logger

  @impl Nostrum.Consumer
  def handle_event({event, guild, _ws_state}) when event in [:GUILD_AVAILABLE, :GUILD_CREATE] do
    case Commands.register_for_guild(guild.id) do
      {:ok, _commands} ->
        :ok

      {:error, reason} ->
        Logger.error("could not register commands for guild #{guild.id}: #{inspect(reason)}")
    end
  end

  @impl Nostrum.Consumer
  def handle_event({:INTERACTION_CREATE, interaction, _ws_state}) do
    case Invocation.from_gateway(interaction) do
      {:ok, invocation} -> respond(invocation)
      :error -> :ok
    end
  end

  @impl Nostrum.Consumer
  def handle_event(_event), do: :ok

  defp respond(invocation) do
    Locale.put(invocation.locale)

    with :ok <- Api.create_interaction_response(invocation.source, Response.defer()) do
      answer = invocation |> Commands.handle() |> text()

      case Api.edit_interaction_response(invocation.source, Response.content(answer)) do
        {:ok, _message} -> :ok
        {:error, reason} -> Logger.error("could not answer interaction: #{inspect(reason)}")
      end
    else
      {:error, reason} -> Logger.error("could not acknowledge interaction: #{inspect(reason)}")
    end
  end

  # Refusals read the same way as confirmations here. The player asked for
  # something and this is what came of it; which tuple it arrived in is our
  # business, not theirs.
  defp text({:ok, message}), do: message
  defp text({:error, message}), do: message
end
