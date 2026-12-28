defmodule Yabet.Utils.Gp do
  @moduledoc """
  Formats gp amounts the way the game and the community write them.

  `50_000_000` reads as `50M`, never as `50,000,000`. Anything that does not land
  on a round unit keeps one decimal (`1.5B`) and drops it when it is zero, so
  round numbers stay round.
  """

  @units [
    {1_000_000_000_000, "T"},
    {1_000_000_000, "B"},
    {1_000_000, "M"},
    {1_000, "K"}
  ]

  @doc """
  ## Examples

      iex> Yabet.Utils.Gp.format(50_000_000)
      "50M"

      iex> Yabet.Utils.Gp.format(1_500_000_000)
      "1.5B"

      iex> Yabet.Utils.Gp.format(750)
      "750"

  """
  @spec format(integer()) :: String.t()
  def format(amount) when is_integer(amount) and amount < 0, do: "-" <> format(-amount)

  def format(amount) when is_integer(amount) do
    case Enum.find(@units, fn {threshold, _suffix} -> amount >= threshold end) do
      nil -> Integer.to_string(amount)
      {threshold, suffix} -> scaled(amount, threshold) <> suffix
    end
  end

  # Rounded to a tenth of the unit, with a trailing `.0` dropped.
  defp scaled(amount, threshold) do
    # In integers, since a float cannot hold every amount.
    tenths = div(amount * 20 + threshold, threshold * 2)

    case {div(tenths, 10), rem(tenths, 10)} do
      {whole, 0} -> Integer.to_string(whole)
      {whole, tenth} -> "#{whole}.#{tenth}"
    end
  end
end
