defmodule YabetWeb.ItemFilters do
  @moduledoc """
  The filters of the item browser, between its URL and `Yabet.Osrs.browse_items/2`.

  The URL holds them so that a search can be shared, reloaded and gone back to. It
  is also typed by hand, so whatever is not understood is dropped rather than
  passed on.
  """

  @flags ~w(members tradeable obtainable)
  @keys ["q", "log" | @flags]

  @doc """
  The filters among `params`, without the ones that do not narrow anything.

  `log_tabs` are the collection log pages there are. A page the wiki has since
  renamed would otherwise match nothing, with no option to show why.

  ## Examples

      iex> YabetWeb.ItemFilters.from_params(%{"q" => " whip ", "members" => "yes", "log" => ""}, [])
      %{"q" => "whip", "members" => "yes"}

      iex> YabetWeb.ItemFilters.from_params(%{"members" => "maybe", "log" => "Zulrha"}, ["Zulrah"])
      %{}

  """
  @spec from_params(map(), [String.t()]) :: %{String.t() => String.t()}
  def from_params(params, log_tabs) do
    for key <- @keys,
        value = clean(params[key]),
        known?(key, value, log_tabs),
        into: %{},
        do: {key, value}
  end

  @doc """
  The arguments they stand for. `log` is either a yes or no, or the name of one
  collection log page.

  ## Examples

      iex> YabetWeb.ItemFilters.to_arguments(%{"q" => "whip", "members" => "no"})
      %{query: "whip", members: false}

      iex> YabetWeb.ItemFilters.to_arguments(%{"log" => "Zulrah"})
      %{collection_log_tab: "Zulrah"}

  """
  @spec to_arguments(%{String.t() => String.t()}) :: map()
  def to_arguments(filters), do: Map.new(filters, &argument/1)

  defp clean(value) when is_binary(value) do
    # Postgres refuses text with a null byte in it.
    value = value |> String.replace("\0", "") |> String.trim() |> String.slice(0, 100)

    if value != "", do: value
  end

  defp clean(_value), do: nil

  defp known?("q", _value, _log_tabs), do: true
  defp known?("log", value, log_tabs), do: value in ["yes", "no" | log_tabs]
  defp known?(_flag, value, _log_tabs), do: value in ["yes", "no"]

  defp argument({"q", query}), do: {:query, query}
  defp argument({"log", value}) when value in ["yes", "no"], do: {:collection_log, value == "yes"}
  defp argument({"log", tab}), do: {:collection_log_tab, tab}
  defp argument({"members", value}), do: {:members, value == "yes"}
  defp argument({"tradeable", value}), do: {:tradeable, value == "yes"}
  defp argument({"obtainable", value}), do: {:obtainable, value == "yes"}
end
