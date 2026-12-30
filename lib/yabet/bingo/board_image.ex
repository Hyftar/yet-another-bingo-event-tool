defmodule Yabet.Bingo.BoardImage do
  @moduledoc """
  Draws a team's board as a PNG: a picture per tile, in a border that says how far
  along it is.

  This is the public page for somewhere that cannot show a page, so the colours are
  the same: red for nothing yet, orange for some progress and green for done.
  """

  alias Yabet.Bingo.Scoreboard
  alias Yabet.Bingo.TileImage
  alias Yabet.Osrs.ImageStore
  alias Yabet.Png

  require Logger

  @tile 88
  @border 5
  @gap 8
  @inside @tile - 2 * @border
  @icon 72
  @patience :timer.seconds(15)

  # Dark either way: that is what Discord mostly is, and what the icons are drawn for.
  @background {0x3A, 0x42, 0x4D}
  # Tailwind's red, orange and green 500, as `YabetWeb.BingoComponents.SlimBoard` has.
  @borders %{
    none: <<0xFB, 0x2C, 0x36, 255>>,
    started: <<0xFF, 0x69, 0x00, 255>>,
    done: <<0x00, 0xC9, 0x50, 255>>
  }

  @typedoc "The inside of every tile, which is the same for every team."
  @type squares :: %{Ash.UUID.t() => [binary()]}

  @doc """
  Gets the pictures and draws the inside of every tile.

  One that cannot be fetched or read leaves its tile empty: a board with a hole in it
  still says how the team is doing.
  """
  @spec squares(Scoreboard.t()) :: squares()
  def squares(%Scoreboard{board: board}) do
    files = Map.new(board.tiles, &{&1.id, TileImage.file(&1)})

    icons =
      files
      |> Map.values()
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq()
      |> Task.async_stream(&icon/1,
        max_concurrency: 4,
        timeout: @patience,
        on_timeout: :kill_task,
        zip_input_on_exit: true
      )
      |> Map.new(&fetched/1)

    Map.new(files, fn {tile_id, file} -> {tile_id, inside(icons[file])} end)
  end

  @doc "The board of one team, as a PNG."
  @spec render(Scoreboard.t(), integer(), squares()) :: binary()
  def render(%Scoreboard{board: board} = scoreboard, team_id, squares) do
    size = board.size * (@tile + @gap) - @gap
    clear = :binary.copy(<<0, 0, 0, 0>>, @gap)
    clear_row = :binary.copy(<<0, 0, 0, 0>>, size)

    board.tiles
    |> Enum.sort_by(&{&1.row, &1.column})
    |> Enum.chunk_every(board.size)
    |> Enum.map(fn tiles ->
      tiles
      |> Enum.map(&framed(squares[&1.id], Scoreboard.progress(scoreboard, team_id, &1.id)))
      |> Enum.zip_with(&Enum.intersperse(&1, clear))
    end)
    |> Enum.intersperse(List.duplicate(clear_row, @gap))
    |> Enum.concat()
    |> then(&Png.encode(size, size, &1))
  end

  defp fetched({:ok, fetched}), do: fetched

  defp fetched({:exit, {file, reason}}) do
    Logger.warning("BoardImage: no picture for #{file}: #{inspect(reason)}")
    {file, nil}
  end

  defp icon(file) do
    with {:ok, data} <- ImageStore.fetch(file),
         {:ok, icon} <- Png.decode(data) do
      {file, icon}
    else
      problem ->
        Logger.warning("BoardImage: no picture for #{file}: #{inspect(problem)}")
        {file, nil}
    end
  end

  defp framed(rows, progress) do
    pixel = Map.fetch!(@borders, progress)
    side = :binary.copy(pixel, @border)
    edge = List.duplicate(:binary.copy(pixel, @tile), @border)

    edge ++ Enum.map(rows, &[side, &1, side]) ++ edge
  end

  defp inside(nil), do: List.duplicate(blank(@inside), @inside)

  defp inside(icon) do
    scale = scale(icon)
    width = max(trunc(icon.width * scale), 1)
    height = max(trunc(icon.height * scale), 1)
    left = div(@inside - width, 2)
    top = div(@inside - height, 2)

    rows =
      for y <- 0..(height - 1) do
        row = elem(icon.rows, min(trunc(y / scale), icon.height - 1))

        pixels =
          for x <- 0..(width - 1) do
            blend(binary_part(row, min(trunc(x / scale), icon.width - 1) * 4, 4))
          end

        IO.iodata_to_binary([blank(left), pixels, blank(@inside - width - left)])
      end

    List.duplicate(blank(@inside), top) ++
      rows ++ List.duplicate(blank(@inside), @inside - height - top)
  end

  # Whole steps when enlarging, or pixel art comes out lopsided.
  defp scale(%{width: width, height: height}) do
    case min(@icon / width, @icon / height) do
      room when room >= 1 -> min(trunc(room), 2)
      room -> room
    end
  end

  defp blank(count) do
    {red, green, blue} = @background
    :binary.copy(<<red, green, blue, 255>>, count)
  end

  defp blend(<<red, green, blue, alpha>>) do
    {back_red, back_green, back_blue} = @background

    <<mix(red, back_red, alpha), mix(green, back_green, alpha), mix(blue, back_blue, alpha), 255>>
  end

  defp mix(front, back, alpha), do: div(front * alpha + back * (255 - alpha), 255)
end
