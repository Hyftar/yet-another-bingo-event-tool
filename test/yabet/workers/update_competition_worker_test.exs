defmodule Yabet.Workers.UpdateCompetitionWorkerTest do
  # The WOM stub and the cache are global, so these run serially.
  use ExUnit.Case, async: false
  use Oban.Testing, repo: Yabet.Repo

  import ExUnit.CaptureLog

  require Logger

  alias Yabet.Workers.UpdateCompetitionWorker

  @competition_id "12345"
  @verification_code "super-secret-code"

  setup do
    System.put_env("WOM_COMPETITION_ID", @competition_id)
    System.put_env("WOM_VERIFICATION_CODE", @verification_code)
    Yabet.WOM.invalidate_cache()

    on_exit(fn ->
      System.delete_env("WOM_COMPETITION_ID")
      System.delete_env("WOM_VERIFICATION_CODE")
      Yabet.WOM.invalidate_cache()
    end)

    :ok
  end

  # Answers the update-all call with `status`/`body` and reports the request back
  # so the test can assert on the method, path and payload.
  defp stub_wom(status, body) do
    test_pid = self()

    Req.Test.stub(Yabet.WOM.Client, fn conn ->
      {:ok, raw, conn} = Plug.Conn.read_body(conn)
      send(test_pid, {:wom, conn.method, conn.request_path, Jason.decode!(raw)})

      conn
      |> Plug.Conn.put_status(status)
      |> Req.Test.json(body)
    end)
  end

  defp requests do
    receive do
      {:wom, method, path, body} -> [{method, path, body} | requests()]
    after
      0 -> []
    end
  end

  test "asks WOM to update every participant of the configured competition" do
    # The success line is logged at :info, which the test config filters out.
    previous_level = Logger.level()
    Logger.configure(level: :info)
    on_exit(fn -> Logger.configure(level: previous_level) end)

    stub_wom(200, %{"count" => 42, "message" => "42 outdated players are being updated."})

    log = capture_log(fn -> assert :ok = perform_job(UpdateCompetitionWorker, %{}) end)

    assert [{"POST", "/v2/competitions/12345/update-all", body}] = requests()
    assert body == %{"verificationCode" => @verification_code}

    assert log =~ "42 outdated players are being updated."
    # The verification code is a secret and must never reach the logs.
    refute log =~ @verification_code
  end

  test "cancels without calling WOM when the competition id is missing" do
    System.delete_env("WOM_COMPETITION_ID")
    stub_wom(200, %{})

    log =
      capture_log(fn ->
        assert {:cancel, {:missing_env, "WOM_COMPETITION_ID"}} =
                 perform_job(UpdateCompetitionWorker, %{})
      end)

    assert requests() == []
    assert log =~ "not configured"
  end

  test "cancels without calling WOM when the competition id is not a number" do
    System.put_env("WOM_COMPETITION_ID", "not-a-number")
    stub_wom(200, %{})

    capture_log(fn ->
      assert {:cancel, {:invalid_env, "WOM_COMPETITION_ID", "not-a-number"}} =
               perform_job(UpdateCompetitionWorker, %{})
    end)

    assert requests() == []
  end

  test "cancels without calling WOM when the verification code is missing" do
    System.delete_env("WOM_VERIFICATION_CODE")
    stub_wom(200, %{})

    capture_log(fn ->
      assert {:cancel, {:missing_env, "WOM_VERIFICATION_CODE"}} =
               perform_job(UpdateCompetitionWorker, %{})
    end)

    assert requests() == []
  end

  test "cancels when WOM rejects the verification code" do
    stub_wom(400, %{"message" => "Invalid verification code."})

    log =
      capture_log(fn ->
        assert {:cancel, {:bad_request, 12_345}} = perform_job(UpdateCompetitionWorker, %{})
      end)

    assert log =~ "WOM rejected the update"
    refute log =~ @verification_code
  end

  test "cancels when the competition no longer exists" do
    stub_wom(404, %{"message" => "Competition not found."})

    capture_log(fn ->
      assert {:cancel, {:not_found, 12_345}} = perform_job(UpdateCompetitionWorker, %{})
    end)
  end

  test "fails, so Oban retries, when WOM is rate limiting" do
    stub_wom(429, %{"message" => "Too many requests."})

    assert {:error, {:rate_limited, "Too many requests."}} =
             perform_job(UpdateCompetitionWorker, %{})
  end

  test "fails, so Oban retries, when WOM is down" do
    stub_wom(503, %{"message" => "Service unavailable."})

    assert {:error, {:server_error, 503, "Service unavailable."}} =
             perform_job(UpdateCompetitionWorker, %{})
  end
end
