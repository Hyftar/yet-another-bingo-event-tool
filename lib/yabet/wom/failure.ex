defmodule Yabet.WOM.Failure do
  @moduledoc """
  Tells apart why Wise Old Man refused something, for callers that have to decide whether
  to try again and what to tell an admin.

  Takes the reason out of an `{:error, reason}` of `Yabet.WOM.Client`.
  """

  @type kind :: :wrong_code | :opted_out | :not_found | :refused | :rate_limited | :unavailable

  @wrong_code ~w(INCORRECT_VERIFICATION_CODE INCORRECT_GROUP_VERIFICATION_CODE)

  @spec kind(term()) :: kind()
  def kind({:not_found, _message}), do: :not_found
  def kind({:bad_request, _message}), do: :refused
  def kind({:rate_limited, _message}), do: :rate_limited
  def kind({:unexpected_status, 403, %{"code" => code}}) when code in @wrong_code, do: :wrong_code

  def kind({:unexpected_status, 403, %{"code" => "OPTED_OUT_PARTICIPANTS_FOUND"}}),
    do: :opted_out

  def kind({:unexpected_status, _status, _body}), do: :refused
  def kind(_reason), do: :unavailable

  @doc "The players who asked not to be in competitions, when that is what is wrong."
  @spec opted_out(term()) :: [String.t()]
  def opted_out({:unexpected_status, 403, %{"data" => names}}) when is_list(names),
    do: Enum.filter(names, &is_binary/1)

  def opted_out(_reason), do: []

  @doc "What WOM had to say about it, if it said anything."
  @spec message(term()) :: String.t() | nil
  def message({:bad_request, message}), do: message
  def message({:unexpected_status, _status, %{"message" => message}}), do: message
  def message(_reason), do: nil

  @doc "Whether trying again later could work."
  @spec temporary?(term()) :: boolean()
  def temporary?(reason), do: kind(reason) in [:rate_limited, :unavailable]
end
