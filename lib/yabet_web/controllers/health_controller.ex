defmodule YabetWeb.HealthController do
  use YabetWeb, :controller

  require Logger

  @query_timeout_ms 2_000

  @doc """
  Returns 200 when the app can reach the database, 503 when it cannot.

  Plain text rather than JSON: the only consumers are `docker inspect` output
  and whoever is reading it during a deploy.
  """
  def show(conn, _params) do
    case database_status() do
      :ok ->
        conn
        |> put_resp_content_type("text/plain")
        |> send_resp(200, "ok")

      {:error, reason} ->
        Logger.error("Health check failed: database unreachable: #{reason}")

        conn
        |> put_resp_content_type("text/plain")
        |> send_resp(503, "database unreachable")
    end
  end

  defp database_status do
    case Ecto.Adapters.SQL.query(Yabet.Repo, "SELECT 1", [], timeout: @query_timeout_ms) do
      {:ok, _result} -> :ok
      {:error, error} -> {:error, Exception.message(error)}
    end
  rescue
    error -> {:error, Exception.message(error)}
  end
end
