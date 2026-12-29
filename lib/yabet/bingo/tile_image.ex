defmodule Yabet.Bingo.TileImage do
  @moduledoc """
  The picture that stands for a tile where there is no room for its name.

  The item an admin picked for it, or failing that the first item it asks for.
  """

  @doc "The wiki's file name, or `nil`. Needs `:image_item` and each requirement's `:item`."
  @spec file(Yabet.Bingo.Tile.t()) :: String.t() | nil
  def file(%{image_item: %{image: image}}) when is_binary(image), do: image

  def file(%{requirements: requirements}) do
    Enum.find_value(requirements, fn
      %{kind: :item, item: %{image: image}} -> image
      _other -> nil
    end)
  end
end
