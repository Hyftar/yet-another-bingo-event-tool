defmodule Yabet.Bingo.BoardImageTest do
  use Yabet.DataCase, async: true

  alias Yabet.Bingo
  alias Yabet.Bingo.BoardImage
  alias Yabet.Bingo.Scoreboard
  alias Yabet.Bingo.TileImage
  alias Yabet.Osrs.Wiki
  alias Yabet.Png

  import Yabet.Fixtures

  @red <<0xFB, 0x2C, 0x36, 255>>
  @orange <<0xFF, 0x69, 0x00, 255>>
  @green <<0x00, 0xC9, 0x50, 255>>
  @icon <<1, 2, 3, 255>>

  defp pixel(image, x, y), do: binary_part(elem(image.rows, y), x * 4, 4)

  test "draws a picture per tile, in a border for how far along it is" do
    event = event()
    team = team(event)
    [untouched, started, done | _rest] = board(event).tiles

    Bingo.set_tile_image!(untouched, item(%{image: "Coins 5.png"}).id)
    goal = item_goal(root(started), %{quantity: 2, item_id: item(%{image: "Gone.png"}).id})
    player = participant(event, %{team_id: team.id})
    player |> submission() |> Bingo.approve_submission!(%{requirement_id: goal.id})
    Bingo.force_complete_tile!(done.id, team.id)

    Req.Test.stub(Wiki, fn conn ->
      case conn.request_path do
        "/images/Coins_5.png" ->
          Plug.Conn.send_resp(conn, 200, Png.encode(1, 1, [@icon]))

        _missing ->
          Plug.Conn.send_resp(conn, 404, "")
      end
    end)

    scoreboard = Scoreboard.build(event.id)

    {squares, log} =
      ExUnit.CaptureLog.with_log(fn -> BoardImage.squares(scoreboard) end)

    assert log =~ "Gone.png"
    # The next update draws from our copy.
    assert {:ok, _icon} = Yabet.Osrs.ImageStore.fetch("Coins 5.png")
    assert %{data: _data} = Yabet.Osrs.get_item_image!("Coins 5.png")
    assert {:ok, image} = scoreboard |> BoardImage.render(team.id, squares) |> Png.decode()

    # Three tiles of 88 and the two gaps of 8 between them.
    assert {image.width, image.height} == {280, 280}
    assert for(x <- [0, 96, 192], do: pixel(image, x, 0)) == [@red, @orange, @green]
    assert pixel(image, 90, 0) == <<0, 0, 0, 0>>
    # One pixel, doubled, in the middle of the first tile. The one without is empty.
    assert pixel(image, 43, 43) == @icon
    assert pixel(image, 140, 44) == <<0x3A, 0x42, 0x4D, 255>>
  end

  test "a tile without a picture of its own takes that of the first item it asks for" do
    [tile | _rest] = board(event()).tiles
    Bingo.add_metric_goal!(%{parent_id: root(tile).id, metric: "zulrah", target: 1})
    load = [:image_item, requirements: [:item]]
    assert tile |> Ash.load!(load) |> TileImage.file() == nil

    item_goal(root(tile), %{item_id: item(%{image: "Fang.png"}).id})
    assert tile |> Ash.load!(load) |> TileImage.file() == "Fang.png"
  end
end
