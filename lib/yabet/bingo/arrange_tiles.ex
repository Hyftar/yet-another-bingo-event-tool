defmodule Yabet.Bingo.ArrangeTiles do
  @moduledoc """
  Moves the tiles of a board around, which never changes what is on them.

  Runs under a lock on the board, as resizing it does, so the tiles read are the
  tiles moved. Two tiles cannot share a square even for a moment, since the unique
  index is checked row by row, so whatever moves first goes to rows past the edge
  of the board and from there to its new square. Nobody else sees that happen.

  `swap/4` and `shuffle/2` return what they did, which is what `undo/2` needs to
  take it back. Nothing is stored, so that lasts as long as whoever is holding it.
  """

  alias Yabet.Bingo.Board
  alias Yabet.Bingo.Tile

  require Ash.Query

  @enforce_keys [:board_id, :moves]
  defstruct [:board_id, :moves]

  @type square :: {row :: non_neg_integer(), column :: non_neg_integer()}

  @typedoc "Which tiles went from which square to which. Those that stayed put are not in it."
  @type t :: %__MODULE__{
          board_id: Ash.UUID.t(),
          moves: %{Ash.UUID.t() => {square(), square()}}
        }

  @type error :: :not_found | :moved_since

  @doc "Has two tiles trade places."
  @spec swap(Ash.UUID.t(), Ash.UUID.t(), Ash.UUID.t(), keyword()) ::
          {:ok, t()} | {:error, error() | term()}
  def swap(board_id, id, other_id, opts \\ []) do
    arrange(board_id, opts, fn tiles ->
      case {tiles[id], tiles[other_id]} do
        {%Tile{} = tile, %Tile{} = other} ->
          {:ok, %{id => square(other), other_id => square(tile)}}

        _gone ->
          {:error, :not_found}
      end
    end)
  end

  @doc "Puts every tile on a random square."
  @spec shuffle(Ash.UUID.t(), keyword()) :: {:ok, t()} | {:error, error() | term()}
  def shuffle(board_id, opts \\ []) do
    arrange(board_id, opts, fn tiles ->
      squares = tiles |> Map.values() |> Enum.map(&square/1) |> Enum.shuffle()
      {:ok, tiles |> Map.keys() |> Enum.zip(squares) |> Map.new()}
    end)
  end

  @doc """
  Puts the tiles back where they were.

  Refused with `:moved_since` when any of them is no longer where it was left:
  another tile may be on its old square by now.
  """
  @spec undo(t(), keyword()) :: :ok | {:error, error() | term()}
  def undo(%__MODULE__{} = arrangement, opts \\ []) do
    result =
      arrange(arrangement.board_id, opts, fn tiles ->
        untouched? =
          Enum.all?(arrangement.moves, fn {id, {_from, to}} ->
            match?(%Tile{}, tiles[id]) and square(tiles[id]) == to
          end)

        if untouched? do
          {:ok, Map.new(arrangement.moves, fn {id, {from, _to}} -> {id, from} end)}
        else
          {:error, :moved_since}
        end
      end)

    with {:ok, _arrangement} <- result, do: :ok
  end

  # `plan` gets the tiles by id and says which square each should be on. A refusal
  # comes back as a value: `Ash.transact/3` would wrap an error in one of its own.
  defp arrange(board_id, opts, plan) do
    [Board, Tile]
    |> Ash.transact(fn ->
      with {:ok, board} <- lock_board(board_id, opts),
           tiles = tiles(board, opts),
           {:ok, squares} <- plan.(tiles) do
        moves =
          for {id, to} <- squares, from = square(tiles[id]), from != to, into: %{} do
            {id, {from, to}}
          end

        move(board, tiles, moves, opts)
        %__MODULE__{board_id: board.id, moves: moves}
      else
        {:error, reason} -> {:refused, reason}
      end
    end)
    |> case do
      {:ok, {:refused, reason}} -> {:error, reason}
      result -> result
    end
  end

  defp lock_board(board_id, opts) do
    Board
    |> Ash.Query.filter(id == ^board_id)
    |> Ash.Query.lock(:for_update)
    |> Ash.read_one!(opts)
    |> case do
      nil -> {:error, :not_found}
      board -> {:ok, board}
    end
  end

  defp tiles(board, opts) do
    Tile
    |> Ash.Query.filter(board_id == ^board.id)
    |> Ash.read!(opts)
    |> Map.new(&{&1.id, &1})
  end

  defp move(board, tiles, moves, opts) do
    moves
    |> Enum.map(fn {id, {{row, column}, to}} ->
      {place(tiles[id], {row + board.size, column}, opts), to}
    end)
    |> Enum.each(fn {tile, to} -> place(tile, to, opts) end)
  end

  defp place(tile, {row, column}, opts) do
    tile
    |> Ash.Changeset.for_update(:place, %{row: row, column: column}, opts)
    |> Ash.update!()
  end

  defp square(tile), do: {tile.row, tile.column}
end
