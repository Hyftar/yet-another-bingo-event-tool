defmodule Yabet.WOM.Label do
  @moduledoc """
  Makes a title or a team name one that Wise Old Man accepts.

  It runs whitespace together, and measures length the way JavaScript does: in UTF-16
  code units, of which most emoji take two or more.
  """

  @spec fit(String.t(), pos_integer()) :: String.t()
  def fit(text, limit) do
    text
    |> String.replace(~r/\s+/u, " ")
    |> String.trim()
    |> String.graphemes()
    |> Enum.reduce_while({"", 0}, fn grapheme, {kept, length} ->
      length = length + units(grapheme)
      if length <= limit, do: {:cont, {kept <> grapheme, length}}, else: {:halt, {kept, length}}
    end)
    |> elem(0)
    |> String.trim()
  end

  defp units(grapheme) do
    grapheme |> :unicode.characters_to_binary(:utf8, :utf16) |> byte_size() |> div(2)
  end
end
