defmodule Yabet.Bingo.Changes.LayOutTiles do
  @moduledoc """
  Keeps a board's tiles matching its size: creates the squares that are missing
  and removes blank ones that no longer fit.
  """

  use Ash.Resource.Change

  alias Yabet.Bingo.Tile

  require Ash.Query

  @impl Ash.Resource.Change
  def change(changeset, _opts, context) do
    Ash.Changeset.after_action(changeset, fn _changeset, board ->
      opts = Ash.Context.to_opts(context)

      tiles =
        Tile
        |> Ash.Query.filter(board_id == ^board.id)
        |> Ash.Query.load(:blank?)
        |> Ash.read!(opts)

      {kept, dropped} =
        Enum.split_with(tiles, &(&1.row < board.size and &1.column < board.size))

      if Enum.all?(dropped, & &1.blank?) do
        Enum.each(dropped, &Ash.destroy!(&1, opts))
        create_missing(board, kept, opts)
        {:ok, board}
      else
        {:error,
         Ash.Error.Changes.InvalidAttribute.exception(
           field: :size,
           message: "would remove tiles that have something on them"
         )}
      end
    end)
  end

  defp create_missing(board, tiles, opts) do
    taken = MapSet.new(tiles, &{&1.row, &1.column})

    for row <- 0..(board.size - 1),
        column <- 0..(board.size - 1),
        not MapSet.member?(taken, {row, column}) do
      Tile
      |> Ash.Changeset.for_create(:create, %{board_id: board.id, row: row, column: column}, opts)
      |> Ash.create!()
    end
  end
end
