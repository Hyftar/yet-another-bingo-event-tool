defmodule Yabet.WOM do
  @moduledoc """
  Client for the [Wise Old Man API](https://docs.wiseoldman.net/api), the source
  of the OSRS hiscores data bingo progress is scored from.

  The endpoints are grouped by resource:

    * `Yabet.WOM.Players` - player details, gains, snapshots, records
    * `Yabet.WOM.Groups` - group details, hiscores, bulk gains
    * `Yabet.WOM.Competitions` - competition details and standings
    * `Yabet.WOM.Deltas` - the global gains leaderboard

  Every function returns `{:ok, body}` with the decoded JSON, or `{:error, reason}`
  (see `t:Yabet.WOM.Client.error/0`).

      iex> Yabet.WOM.Players.gains("Lynx Titan", period: :week)
      {:ok, %{"startsAt" => ..., "data" => %{...}}}

  ## Rate limits

  WOM allows 20 requests per 60 seconds, or 100 with a `WOM_API_KEY`. Reads are
  memoized for `:cache_ttl` (5 minutes by default) to stay under that, and
  concurrent callers requesting the same thing share a single request. Prefer
  the bulk endpoints (`Yabet.WOM.Groups.bulk_gained/2`,
  `Yabet.WOM.Groups.bulk_hiscores/2`) over looping per player.

  Caching is configured per call via `:ttl`, `:cache` and `:force`, all
  documented on `Yabet.WOM.Client`.
  """

  @doc """
  Drops every cached WOM response.

  See `Yabet.WOM.Client.invalidate_cache/0`.
  """
  @spec invalidate_cache() :: integer()
  defdelegate invalidate_cache, to: Yabet.WOM.Client

  @competition_id_var "WOM_COMPETITION_ID"
  @verification_code_var "WOM_VERIFICATION_CODE"

  @doc """
  The bingo competition's WOM id, read from `WOM_COMPETITION_ID`.
  """
  @spec competition_id() :: {:ok, pos_integer()} | {:error, term()}
  def competition_id do
    with {:ok, value} <- fetch_env(@competition_id_var) do
      case Integer.parse(value) do
        {id, ""} -> {:ok, id}
        _not_an_integer -> {:error, {:invalid_env, @competition_id_var, value}}
      end
    end
  end

  @doc """
  The competition's verification code, read from `WOM_VERIFICATION_CODE`.

  Required by every endpoint that mutates a competition, such as
  `Yabet.WOM.Competitions.update_all/2`. Treat it as a secret: never log it or
  put it in an error message.
  """
  @spec verification_code() :: {:ok, String.t()} | {:error, term()}
  def verification_code do
    fetch_env(@verification_code_var)
  end

  defp fetch_env(var) do
    case System.get_env(var) do
      value when is_binary(value) and value != "" -> {:ok, value}
      _missing -> {:error, {:missing_env, var}}
    end
  end
end
