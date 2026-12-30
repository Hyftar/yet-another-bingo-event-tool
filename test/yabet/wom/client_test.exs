defmodule Yabet.WOM.ClientTest do
  # The Req.Test stub is registered globally, so these run serially.
  use ExUnit.Case, async: false

  alias Yabet.WOM.Client
  alias Yabet.WOM.Competitions
  alias Yabet.WOM.Players

  # Answers every request with `body` and forwards the path and query to the
  # test process so they can be asserted on.
  defp stub(body, status \\ 200) do
    test_pid = self()

    Req.Test.stub(Client, fn conn ->
      send(test_pid, {:request, conn.request_path, conn.query_string})
      Req.Test.json(Plug.Conn.put_status(conn, status), body)
    end)
  end

  describe "params" do
    test "converts snake_case keys to the camelCase the API expects" do
      stub(%{})

      Players.gains("Lynx Titan", start_date: ~U[2026-08-01 00:00:00Z], period: :week)

      assert_received {:request, _path, query}
      assert query =~ "startDate=2026-08-01T00%3A00%3A00Z"
      assert query =~ "period=week"
    end

    test "drops nil params" do
      stub(%{})

      Players.gains("Lynx Titan", period: :week, start_date: nil)

      assert_received {:request, _path, query}
      refute query =~ "startDate"
    end

    test "repeats the key of a list" do
      stub(%{})

      Competitions.details(42, metrics: ["zulrah", :mining])

      assert_received {:request, "/v2/competitions/42", "metrics=zulrah&metrics=mining"}
    end

    test "escapes spaces in usernames" do
      stub(%{})

      Players.details("Lynx Titan")

      assert_received {:request, "/v2/players/Lynx%20Titan", _query}
    end
  end

  describe "errors" do
    test "maps 400 to :bad_request" do
      stub(%{"message" => "Invalid period: nonsense."}, 400)
      assert {:error, {:bad_request, "Invalid period: nonsense."}} = Players.details("Zezima")
    end

    test "maps 429 to :rate_limited" do
      stub(%{"message" => "Too many requests."}, 429)
      assert {:error, {:rate_limited, "Too many requests."}} = Players.details("Zezima")
    end

    test "maps 5xx to :server_error" do
      stub(%{"message" => "Boom."}, 503)
      assert {:error, {:server_error, 503, "Boom."}} = Players.details("Zezima")
    end

    test "maps transport failures to :transport" do
      Req.Test.stub(Client, fn conn -> Req.Test.transport_error(conn, :econnrefused) end)

      assert {:error, {:transport, %Req.TransportError{reason: :econnrefused}}} =
               Players.details("Zezima")
    end

    test "leaves a malformed API key out of the error" do
      # Only the real adapter checks headers, so this needs something to connect to.
      {:ok, listener} = :gen_tcp.listen(0, [])
      {:ok, port} = :inet.port(listener)

      config = Application.get_env(:yabet, Yabet.WOM)
      on_exit(fn -> Application.put_env(:yabet, Yabet.WOM, config) end)

      Application.put_env(:yabet, Yabet.WOM,
        base_url: "http://localhost:#{port}",
        api_key: "secret\n",
        max_retries: 0
      )

      assert {:error, {:transport, {:invalid_header_value, "x-api-key"}}} =
               Players.details("Zezima")
    end
  end
end
