defmodule YabetWeb.EventParams do
  @moduledoc """
  Makes the params of an event form ready for Ash.

  They arrive as strings and need two things first. The datetimes are wall clocks
  in the admin's timezone, which `YabetWeb.DatetimeInput.to_utc/2` turns back into
  instants. And a cleared field arrives as `""` rather than absent, which is not
  the same as `nil` to an integer or a datetime.
  """

  alias YabetWeb.DatetimeInput

  @doc """
  ## Examples

      iex> YabetWeb.EventParams.clean(%{"name" => "Summer Bingo", "prize_pool" => ""}, "Etc/UTC")
      %{"name" => "Summer Bingo", "prize_pool" => nil}

  """
  def clean(params, timezone) do
    params
    |> DatetimeInput.to_utc(timezone)
    |> Map.new(fn
      {key, ""} -> {key, nil}
      pair -> pair
    end)
  end
end
