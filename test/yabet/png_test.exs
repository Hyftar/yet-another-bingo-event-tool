defmodule Yabet.PngTest do
  use ExUnit.Case, async: true

  alias Yabet.Png

  defp png(header, chunks, lines) do
    <<encoded::binary>> = Png.encode(1, 1, [<<0, 0, 0, 0>>])
    <<signature::binary-8, _rest::binary>> = encoded

    [{"IHDR", header} | chunks]
    |> Kernel.++([{"IDAT", :zlib.compress(lines)}, {"IEND", ""}])
    |> Enum.map(fn {type, data} ->
      [<<byte_size(data)::32>>, type, data, <<:erlang.crc32([type, data])::32>>]
    end)
    |> then(&IO.iodata_to_binary([signature, &1]))
  end

  defp header(width, height, depth, colour, interlace \\ 0) do
    <<width::32, height::32, depth, colour, 0, 0, interlace>>
  end

  test "reads back what it writes" do
    rows = [<<1, 2, 3, 255, 4, 5, 6, 0>>, <<7, 8, 9, 128, 10, 11, 12, 13>>]
    assert {:ok, %{width: 2, height: 2, rows: read}} = Png.decode(Png.encode(2, 2, rows))
    assert Tuple.to_list(read) == rows
  end

  test "undoes every kind of line filter" do
    # Grey, one byte to a pixel: each line says 10, 20, 30 in its own way.
    lines = [<<0, 10, 20, 30>>, <<1, 10, 10, 10>>, <<2, 0, 0, 0>>, <<3, 5, 5, 5>>, <<4, 0, 0, 0>>]
    assert {:ok, image} = Png.decode(png(header(3, 5, 8, 0), [], lines))

    expected = <<10, 10, 10, 255, 20, 20, 20, 255, 30, 30, 30, 255>>
    assert image.rows |> Tuple.to_list() |> Enum.uniq() == [expected]
  end

  test "reads palettes, with their transparency and several pixels to a byte" do
    chunks = [{"PLTE", <<255, 0, 0, 0, 255, 0>>}, {"tRNS", <<0>>}]
    assert {:ok, image} = Png.decode(png(header(3, 1, 1, 3), chunks, <<0, 0b01100000>>))
    assert image.rows == {<<255, 0, 0, 0, 0, 255, 0, 255, 0, 255, 0, 255>>}
  end

  test "turns down what it cannot read" do
    interlaced = png(header(1, 1, 8, 0, 1), [], <<0, 0>>)
    huge = png(header(100_000, 100_000, 8, 0), [], <<0, 0>>)
    short = png(header(4, 4, 8, 0), [], <<0, 0>>)
    no_palette = png(header(1, 1, 8, 3), [], <<0, 0>>)
    truncated = binary_part(Png.encode(1, 1, [<<1, 2, 3, 4>>]), 0, 40)

    for data <- ["", "GIF89a", interlaced, huge, short, no_palette, truncated] do
      assert Png.decode(data) == :error
    end
  end
end
