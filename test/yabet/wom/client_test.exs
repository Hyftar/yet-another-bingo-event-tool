defmodule Yabet.WOM.ClientTest do
  # Memoize's cache is global, so these run serially.
  use ExUnit.Case, async: false

  alias Yabet.WOM.Client
  alias Yabet.WOM.Players

  setup do
    Yabet.WOM.invalidate_cache()
    on_exit(&Yabet.WOM.invalidate_cache/0)
    :ok
  end

  # Answers every request with `body` and forwards the conn to the test process
  # so requests can be counted and asserted on.
  defp stub(body, status \\ 200) do
    test_pid = self()

    Req.Test.stub(Client, fn conn ->
      send(test_pid, {:request, conn.request_path, conn.query_string})
      Req.Test.json(Plug.Conn.put_status(conn, status), body)
    end)
  end

  defp with_cache_ttl(ttl, fun) do
    previous = Application.get_env(:yabet, Yabet.WOM)
    Application.put_env(:yabet, Yabet.WOM, Keyword.put(previous, :cache_ttl, ttl))
    on_exit(fn -> Application.put_env(:yabet, Yabet.WOM, previous) end)
    fun.()
  end

  defp request_count do
    receive do
      {:request, _path, _query} -> 1 + request_count()
    after
      0 -> 0
    end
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

    test "escapes spaces in usernames" do
      stub(%{})

      Players.details("Lynx Titan")

      assert_received {:request, "/v2/players/Lynx%20Titan", _query}
    end
  end

  describe "caching" do
    test "serves repeat requests from the cache" do
      with_cache_ttl(:timer.minutes(5), fn ->
        stub(%{"id" => 1})

        assert {:ok, body} = Players.details("Zezima")
        assert {:ok, ^body} = Players.details("Zezima")
        assert {:ok, ^body} = Players.details("Zezima")

        assert request_count() == 1
      end)
    end

    test "caches per path and params, not per player" do
      with_cache_ttl(:timer.minutes(5), fn ->
        stub(%{})

        Players.gains("Zezima", period: :week)
        Players.gains("Zezima", period: :month)
        Players.gains("Zezima", period: :week)

        assert request_count() == 2
      end)
    end

    test "params in a different order share a cache entry" do
      with_cache_ttl(:timer.minutes(5), fn ->
        stub(%{})

        Players.snapshots("Zezima", limit: 10, period: :week)
        Players.snapshots("Zezima", period: :week, limit: 10)

        assert request_count() == 1
      end)
    end

    test "force: true refetches and recaches" do
      with_cache_ttl(:timer.minutes(5), fn ->
        stub(%{})

        Players.details("Zezima")
        Players.details("Zezima", force: true)
        Players.details("Zezima")

        assert request_count() == 2
      end)
    end

    test "cache: false bypasses the cache entirely" do
      with_cache_ttl(:timer.minutes(5), fn ->
        stub(%{})

        Players.details("Zezima", cache: false)
        Players.details("Zezima", cache: false)

        assert request_count() == 2
      end)
    end

    test "expired entries are refetched" do
      with_cache_ttl(1, fn ->
        stub(%{})

        Players.details("Zezima")
        Process.sleep(10)
        Players.details("Zezima")

        assert request_count() == 2
      end)
    end

    test "does not cache failures" do
      with_cache_ttl(:timer.minutes(5), fn ->
        stub(%{"message" => "Player not found"}, 404)

        assert {:error, {:not_found, "Player not found"}} = Players.details("Zezima")
        assert {:error, {:not_found, "Player not found"}} = Players.details("Zezima")

        assert request_count() == 2
      end)
    end

    test "POST requests are never cached" do
      with_cache_ttl(:timer.minutes(5), fn ->
        stub(%{})

        Players.update("Zezima")
        Players.update("Zezima")

        assert request_count() == 2
      end)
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
  end
end
