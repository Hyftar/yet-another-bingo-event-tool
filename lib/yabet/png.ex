defmodule Yabet.Png do
  @moduledoc """
  Reads and writes PNG images, in plain Elixir.

  It exists to draw small boards out of small icons. A real image library would mean
  a precompiled native one, and the deploy host's CPU is too old to count on those.
  Every kind of PNG can be read except interlaced ones, but it goes byte by byte, so
  `decode/1` refuses anything larger than an icon has any reason to be.
  """

  @signature <<0x89, "PNG\r\n", 0x1A, "\n">>
  @largest 512

  @enforce_keys [:width, :height, :rows]
  defstruct [:width, :height, :rows]

  @typedoc "`rows` holds a binary per row, four bytes (RGBA) to a pixel."
  @type t :: %__MODULE__{width: pos_integer(), height: pos_integer(), rows: tuple()}

  @doc "The image in `data`, or `:error` for anything that cannot be read."
  @spec decode(binary()) :: {:ok, t()} | :error
  def decode(<<@signature, rest::binary>>) do
    with {:ok, chunks} <- chunks(rest, %{}),
         %{"IHDR" => <<width::32, height::32, depth, colour, 0, 0, 0>>, "IDAT" => data} <- chunks,
         true <- width in 1..@largest and height in 1..@largest,
         {:ok, channels} <- channels(colour, depth) do
      header = %{width: width, height: height, depth: depth, colour: colour, channels: channels}
      {:ok, %__MODULE__{width: width, height: height, rows: rows(header, chunks, data)}}
    else
      _unreadable -> :error
    end
  rescue
    # Truncated or corrupt data, which can come apart at any point in here.
    _error in [ArgumentError, ErlangError, FunctionClauseError, MatchError] -> :error
  end

  def decode(_not_a_png), do: :error

  @doc "Writes an image from its rows, given as iodata with four bytes to a pixel."
  @spec encode(pos_integer(), pos_integer(), [iodata()]) :: binary()
  def encode(width, height, rows) do
    pixels = rows |> Enum.map(&[0, &1]) |> :zlib.compress()

    IO.iodata_to_binary([
      @signature,
      chunk("IHDR", <<width::32, height::32, 8, 6, 0, 0, 0>>),
      chunk("IDAT", pixels),
      chunk("IEND", "")
    ])
  end

  defp chunk(type, data) do
    [<<byte_size(data)::32>>, type, data, <<:erlang.crc32([type, data])::32>>]
  end

  # The pixel data may come in several pieces, which belong together.
  defp chunks(<<_length::32, "IEND", _rest::binary>>, found), do: {:ok, found}

  defp chunks(
         <<length::32, type::binary-4, data::binary-size(length), _crc::32, rest::binary>>,
         found
       ) do
    chunks(rest, Map.update(found, type, data, &(&1 <> data)))
  end

  defp chunks(_truncated, _found), do: :error

  defp channels(0, depth) when depth in [1, 2, 4, 8, 16], do: {:ok, 1}
  defp channels(2, depth) when depth in [8, 16], do: {:ok, 3}
  defp channels(3, depth) when depth in [1, 2, 4, 8], do: {:ok, 1}
  defp channels(4, depth) when depth in [8, 16], do: {:ok, 2}
  defp channels(6, depth) when depth in [8, 16], do: {:ok, 4}
  defp channels(_colour, _depth), do: :error

  defp rows(header, chunks, data) do
    bits = header.width * header.channels * header.depth
    length = div(bits + 7, 8)
    # How far back the byte to the left is. Never less than one.
    step = max(div(header.channels * header.depth, 8), 1)
    size = (length + 1) * header.height
    <<raw::binary-size(size), _extra::binary>> = :zlib.uncompress(data)

    {rows, _last} =
      Enum.map_reduce(1..header.height, :binary.copy(<<0>>, length + step), fn row, above ->
        <<filter, bytes::binary>> = binary_part(raw, (row - 1) * (length + 1), length + 1)
        line = unfilter(bytes, filter, above, step, 0, :binary.copy(<<0>>, step))
        <<_padding::binary-size(step), clean::binary>> = line
        {pixels(clean, header, chunks), line}
      end)

    List.to_tuple(rows)
  end

  # Both lines start with a pixel's worth of zeros, standing in for what would be to
  # the left of the first one.
  defp unfilter(<<>>, _filter, _above, _step, _at, line), do: line

  defp unfilter(<<byte, rest::binary>>, filter, above, step, at, line) do
    left = :binary.at(line, at)
    up = :binary.at(above, at + step)

    predicted =
      case filter do
        0 -> 0
        1 -> left
        2 -> up
        3 -> div(left + up, 2)
        4 -> paeth(left, up, :binary.at(above, at))
      end

    unfilter(rest, filter, above, step, at + 1, <<line::binary, byte + predicted>>)
  end

  defp paeth(left, up, corner) do
    guess = left + up - corner
    {left_off, up_off, corner_off} = {abs(guess - left), abs(guess - up), abs(guess - corner)}

    cond do
      left_off <= up_off and left_off <= corner_off -> left
      up_off <= corner_off -> up
      true -> corner
    end
  end

  defp pixels(line, %{depth: depth} = header, chunks) do
    line
    |> samples(depth)
    |> Enum.take(header.width * header.channels)
    |> Enum.chunk_every(header.channels)
    |> Enum.map(&rgba(&1, header.colour, Bitwise.bsl(1, depth) - 1, chunks))
    |> IO.iodata_to_binary()
  end

  defp samples(line, depth), do: for(<<sample::size(depth) <- line>>, do: sample)

  defp rgba([index], 3, _most, chunks) do
    [binary_part(chunks["PLTE"], index * 3, 3), palette_alpha(chunks["tRNS"], index)]
  end

  defp rgba([grey], 0, most, chunks) do
    level = scale(grey, most)
    [level, level, level, if(chunks["tRNS"] == <<grey::16>>, do: 0, else: 255)]
  end

  defp rgba([red, green, blue], 2, most, chunks) do
    alpha = if chunks["tRNS"] == <<red::16, green::16, blue::16>>, do: 0, else: 255
    [scale(red, most), scale(green, most), scale(blue, most), alpha]
  end

  defp rgba([grey, alpha], 4, most, _chunks) do
    level = scale(grey, most)
    [level, level, level, scale(alpha, most)]
  end

  defp rgba(samples, 6, most, _chunks), do: Enum.map(samples, &scale(&1, most))

  defp palette_alpha(alphas, index) when is_binary(alphas) and index < byte_size(alphas) do
    :binary.at(alphas, index)
  end

  defp palette_alpha(_alphas, _index), do: 255

  defp scale(sample, most), do: div(sample * 255, most)
end
