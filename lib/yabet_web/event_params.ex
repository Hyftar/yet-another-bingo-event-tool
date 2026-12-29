defmodule YabetWeb.EventParams do
  @moduledoc """
  Makes the params of an event form ready for Ash.

  They arrive as strings and need two things first. The datetimes are wall clocks
  in the admin's timezone, which `YabetWeb.DatetimeInput.to_utc/2` turns back into
  instants. And a cleared field arrives as `""` rather than absent, which is not
  the same as `nil` to an integer or a datetime.

  A blank verification code is left out instead. The saved one is never sent to the
  browser, so blank only says that nothing was typed.
  """

  alias YabetWeb.DatetimeInput

  @code "wom_verification_code"

  @doc """
  ## Examples

      iex> YabetWeb.EventParams.clean(%{"name" => "Summer Bingo", "prize_pool" => ""}, "Etc/UTC")
      %{"name" => "Summer Bingo", "prize_pool" => nil}

      iex> YabetWeb.EventParams.clean(%{"wom_verification_code" => " "}, "Etc/UTC")
      %{}

  """
  def clean(params, timezone) do
    params
    |> drop_blank_code()
    |> DatetimeInput.to_utc(timezone)
    |> Map.new(fn
      {key, ""} -> {key, nil}
      pair -> pair
    end)
  end

  defp drop_blank_code(%{@code => code} = params) when is_binary(code) do
    if String.trim(code) == "", do: Map.delete(params, @code), else: params
  end

  defp drop_blank_code(params), do: params
end
