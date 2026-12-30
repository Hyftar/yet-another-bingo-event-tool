defmodule Yabet.Osrs.Activity do
  @moduledoc """
  On which of the last days an account gained any experience.

  Worked out from the readings Wise Old Man took of its overall experience, the way the
  heatmap on its website is. Days are UTC, and a gain counts for the day it was noticed.

  WOM only looks at an account when somebody asks it to, so a day without a gain can
  also be a day nobody looked. That is why the days we can tell about are kept apart:

    * a gain between two readings makes the day of the second one active and known. The
      days in between stay unknown, as it could have been any of them.
    * no gain between two readings makes every day up to the second one known.
  """

  @window 30

  @type t :: %{active: [Date.t()], known: [Date.t()]}

  @doc "How many days are looked at, today included."
  @spec window() :: pos_integer()
  def window, do: @window

  @doc "The first of the days looked at when `last` is the last one."
  @spec first_day(Date.t()) :: Date.t()
  def first_day(last), do: Date.add(last, 1 - @window)

  @doc """
  Sorts out the days up to `today`.

  `timeline` is WOM's, in any order. It should start a day early, as the first reading
  only serves to compare the second one with.
  """
  @spec days([map()], Date.t()) :: t()
  def days(timeline, today) do
    pairs =
      timeline
      |> Enum.flat_map(&reading/1)
      |> Enum.sort_by(&elem(&1, 0), DateTime)
      |> then(&Enum.zip(&1, Enum.drop(&1, 1)))

    %{
      active: pairs |> Enum.filter(&gain?/1) |> Enum.map(&noticed/1) |> within(today),
      known: pairs |> Enum.flat_map(&known/1) |> within(today)
    }
  end

  # -1 is an account that was not on the hiscores.
  defp reading(%{"value" => value, "date" => date}) when is_number(value) and value >= 0 do
    case DateTime.from_iso8601(date) do
      {:ok, at, _offset} -> [{at, value}]
      {:error, _reason} -> []
    end
  end

  defp reading(_other), do: []

  defp gain?({{_from, before}, {_to, now}}), do: now > before

  defp noticed({_before, {at, _value}}), do: DateTime.to_date(at)

  defp known({{from, _before}, {to, _now}} = pair) do
    last = DateTime.to_date(to)
    next = from |> DateTime.to_date() |> Date.add(1)

    if gain?(pair) or Date.after?(next, last),
      do: [last],
      else: Enum.to_list(Date.range(next, last))
  end

  defp within(days, today) do
    first = first_day(today)

    days
    |> Enum.uniq()
    |> Enum.reject(&(Date.before?(&1, first) or Date.after?(&1, today)))
    |> Enum.sort(Date)
  end
end
