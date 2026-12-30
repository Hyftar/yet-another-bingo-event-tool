defmodule Yabet.Discord.Failure do
  @moduledoc """
  Tells apart why Discord refused something, for callers that have to decide whether to
  try again and what to tell an admin.

  Takes the reason out of an `{:error, reason}` of `Yabet.Discord.Api`, or the one
  `Yabet.Discord.Announcer` wraps it in.
  """

  @type kind :: :discord_disabled | :forbidden | :not_found | :refused | :unavailable

  @spec kind(term()) :: kind()
  def kind({:discord, reason}), do: kind(reason)
  def kind(:discord_disabled), do: :discord_disabled
  def kind(%{status_code: status}) when status in [401, 403], do: :forbidden
  def kind(%{status_code: 404}), do: :not_found
  # Too many requests is the one refusal that goes away by itself.
  def kind(%{status_code: status}) when status in 400..499 and status != 429, do: :refused
  def kind(_reason), do: :unavailable

  @doc "Whether what was asked about does not exist (anymore)."
  @spec gone?(term()) :: boolean()
  def gone?(reason), do: kind(reason) == :not_found

  @doc "Whether trying again later could work."
  @spec temporary?(term()) :: boolean()
  def temporary?(reason), do: kind(reason) == :unavailable
end
