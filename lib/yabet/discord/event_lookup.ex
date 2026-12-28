defmodule Yabet.Discord.EventLookup do
  @moduledoc """
  Works out which event a slash command is about.

  A command carries no event: all the bot knows is the Discord server it came
  from. One live event in that server is the ordinary case and resolves cleanly.

  Two is not an error in the data -- a clan may well run a main bingo and a side
  one at once -- but it is unanswerable from a bare `/register`, so it comes back
  as `{:error, :ambiguous}` and the bot asks an organiser to sort it out rather
  than guessing which one a player meant and quietly entering them in the wrong
  bingo.
  """

  alias Yabet.Bingo.Event

  @spec for_guild(String.t() | nil, keyword()) ::
          {:ok, Event.t()} | {:error, :no_event | :ambiguous | :not_in_guild}
  def for_guild(guild_id, opts \\ [])

  def for_guild(nil, _opts), do: {:error, :not_in_guild}

  def for_guild(guild_id, opts) do
    guild_id
    |> Yabet.Bingo.list_events_for_discord_guild!([load: [:registration_open?]] ++ opts)
    |> case do
      [] ->
        {:error, :no_event}

      [event] ->
        {:ok, event}

      several ->
        only_registrable(several)
    end
  end

  @doc """
  The event a drop belongs to: the one in play, ignoring any only open for
  registration, so announcing the next bingo does not make `/submit` ambiguous.
  """
  @spec in_play_for_guild(String.t() | nil, keyword()) ::
          {:ok, Event.t()} | {:error, :no_event | :ambiguous | :not_in_guild}
  def in_play_for_guild(nil, _opts), do: {:error, :not_in_guild}

  def in_play_for_guild(guild_id, opts) do
    guild_id
    |> Yabet.Bingo.list_events_for_discord_guild!([load: [:in_play?]] ++ opts)
    |> Enum.filter(& &1.in_play?)
    |> case do
      [] -> {:error, :no_event}
      [event] -> {:ok, event}
      _several -> {:error, :ambiguous}
    end
  end

  # Several live events are only clear-cut when a single one takes registrations.
  defp only_registrable(events) do
    case Enum.filter(events, & &1.registration_open?) do
      [event] -> {:ok, event}
      _none_or_several -> {:error, :ambiguous}
    end
  end
end
