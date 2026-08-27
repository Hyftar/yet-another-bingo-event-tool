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
    case Yabet.Bingo.list_events_for_discord_guild!(guild_id, opts) do
      [] ->
        {:error, :no_event}

      [event] ->
        {:ok, event}

      several ->
        several
        |> only_open_events()
        |> case do
          [] -> {:error, :no_event}
          [event] -> {:ok, event}
          _several -> {:error, :ambiguous}
        end
    end
  end

  defp only_open_events(events) do
    now = DateTime.utc_now()

    events
    |> Enum.filter(fn event ->
      (DateTime.after?(event.ends_at, now) and is_nil(event.registration_closes_at)) or
        (not is_nil(event.registration_closes_at) and
           DateTime.before?(event.registration_closes_at, now))
    end)
  end
end
