defmodule YabetWeb.ItemImageController do
  @moduledoc "Serves item icons to anybody, since the public board shows them."

  use YabetWeb, :controller

  alias Yabet.Osrs.ImageStore

  require Logger

  def show(conn, %{"file_name" => file_name}) do
    case ImageStore.fetch(file_name) do
      {:ok, data} ->
        # A day and not for good: the icon can change without its name changing.
        conn
        |> put_resp_content_type("image/png", nil)
        |> put_resp_header("x-content-type-options", "nosniff")
        |> put_resp_header("cache-control", "public, max-age=86400")
        |> send_resp(200, data)

      {:error, reason} when reason in [:unknown_image, :failed_recently] ->
        missing(conn)

      # Too many at once. The icon may well be there, so this is not worth remembering.
      {:error, :busy} ->
        conn |> put_resp_header("cache-control", "no-store") |> send_resp(503, "")

      {:error, reason} ->
        Logger.warning(
          "ItemImageController: no picture for #{inspect(file_name)}: #{inspect(reason)}"
        )

        missing(conn)
    end
  end

  # Remembered for a little while, so that a page is not asking again on every visit.
  defp missing(conn) do
    conn
    |> put_resp_header("cache-control", "public, max-age=300")
    |> send_resp(404, "")
  end
end
