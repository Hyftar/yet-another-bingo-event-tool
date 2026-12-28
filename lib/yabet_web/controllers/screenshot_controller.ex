defmodule YabetWeb.ScreenshotController do
  @moduledoc "Serves submission screenshots to admins."

  use YabetWeb, :controller

  alias Yabet.Bingo

  def show(conn, %{"id" => id}) do
    with {:ok, id} <- Ecto.UUID.cast(id),
         {:ok, screenshot} <- Bingo.get_screenshot(id, actor: conn.assigns.current_user) do
      # Safe to send as it is: the type was read from the bytes when the image was
      # stored, and it never changes once it has been.
      conn
      |> put_resp_content_type(screenshot.content_type, nil)
      |> put_resp_header("x-content-type-options", "nosniff")
      |> put_resp_header("cache-control", "private, max-age=86400, immutable")
      |> send_resp(200, screenshot.data)
    else
      _not_found -> send_resp(conn, 404, "")
    end
  end
end
