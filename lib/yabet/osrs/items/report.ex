defmodule Yabet.Osrs.Items.Report do
  @moduledoc "The summary printed after an item import, from Mix or from a release."

  @most_names 25

  @spec render(Yabet.Osrs.Items.Import.result()) :: String.t()
  def render(result) do
    """
    items:   #{result.total}
    new:     #{length(result.created)}
    updated: #{result.updated}\
    """ <> names(result.created)
  end

  # The first import creates everything, and nobody wants that list.
  defp names(names) when names == [] or length(names) > @most_names, do: ""
  defp names(names), do: "\n\n" <> Enum.map_join(names, "\n", &"  #{&1}")
end
