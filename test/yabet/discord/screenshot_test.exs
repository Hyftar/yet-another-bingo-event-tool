defmodule Yabet.Discord.ScreenshotTest do
  use ExUnit.Case, async: true

  alias Yabet.Discord.Screenshot

  import Yabet.Fixtures, only: [png: 0]

  @url "https://cdn.discordapp.com/attachments/1/2/drop.png"

  defp serve(body, status \\ 200) do
    Req.Test.stub(Screenshot, &Plug.Conn.send_resp(&1, status, body))
  end

  defp fetch(attrs \\ %{}), do: Screenshot.fetch(Map.merge(%{url: @url, size: 100}, attrs))

  test "names the type from the bytes" do
    for {body, type} <- [
          {png(), "image/png"},
          {<<0xFF, 0xD8, 0xFF, 0xE0>>, "image/jpeg"},
          {"GIF89a", "image/gif"},
          {"RIFF\0\0\0\0WEBPVP8 ", "image/webp"}
        ] do
      serve(body)
      assert {:ok, %{data: ^body, content_type: ^type}} = fetch()
    end
  end

  test "refuses a page dressed up as an image" do
    serve("<html><script>alert(1)</script></html>")
    assert fetch() == {:error, :not_an_image}
  end

  test "refuses a file that is too large before downloading it" do
    assert fetch(%{size: 16 * 1024 * 1024}) == {:error, :too_large}
  end

  test "only ever fetches from Discord, over https" do
    for url <- ["https://example.com/drop.png", "http://cdn.discordapp.com/drop.png"] do
      assert {:error, {:unavailable, {:unexpected_host, _host}}} = fetch(%{url: url})
    end
  end

  test "reports a link that no longer works" do
    serve("", 404)
    assert fetch() == {:error, {:unavailable, {:status, 404}}}
  end
end
