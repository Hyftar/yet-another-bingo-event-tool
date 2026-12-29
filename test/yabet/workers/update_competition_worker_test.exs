defmodule Yabet.Workers.UpdateCompetitionWorkerTest do
  # The WOM stub is global, so these run serially.
  use Yabet.DataCase, async: false
  use Oban.Testing, repo: Yabet.Repo

  import ExUnit.CaptureLog
  import Yabet.Fixtures

  alias Yabet.Repo
  alias Yabet.Workers.UpdateCompetitionDispatchWorker
  alias Yabet.Workers.UpdateCompetitionWorker

  @code "123-456-789"

  setup do
    # What is refreshed, or not, is logged at :info, which the test config leaves out.
    level = Logger.level()
    Logger.configure(level: :info)
    on_exit(fn -> Logger.configure(level: level) end)
  end

  defp with_competition(attrs \\ %{}) do
    event(Map.merge(%{wom_competition_id: 12_345, wom_verification_code: @code}, attrs))
  end

  # Answers with `status`/`body` and reports the request back to the test.
  defp stub_wom(status, body) do
    test_pid = self()

    Req.Test.stub(Yabet.WOM.Client, fn conn ->
      {:ok, raw, conn} = Plug.Conn.read_body(conn)
      send(test_pid, {:wom, conn.method, conn.request_path, Jason.decode!(raw)})
      conn |> Plug.Conn.put_status(status) |> Req.Test.json(body)
    end)
  end

  # The result and what was logged, which must never have the code in it.
  defp refresh(event) do
    {result, log} =
      with_log(fn -> perform_job(UpdateCompetitionWorker, %{event_id: event.id}) end)

    refute log =~ @code
    refute inspect(result) =~ @code
    {result, log}
  end

  test "asks WOM to update every participant of the event's competition" do
    stub_wom(200, %{"count" => 42, "message" => "42 outdated players are being updated."})

    assert {:ok, log} = refresh(with_competition())
    assert_received {:wom, "POST", "/v2/competitions/12345/update-all", body}
    assert body == %{"verificationCode" => @code}
    assert log =~ "42 outdated players are being updated."
  end

  test "leaves WOM alone without a competition, a code, or an event" do
    stub_wom(200, %{})

    assert {{:cancel, :no_competition}, _log} =
             refresh(with_competition(%{wom_competition_id: nil}))

    assert {{:cancel, :no_code}, log} = refresh(with_competition(%{wom_verification_code: nil}))
    assert log =~ "no verification code"
    assert {{:cancel, {:event_not_found, _id}}, _log} = refresh(%{id: Ecto.UUID.generate()})
    refute_received {:wom, _method, _path, _body}
  end

  test "says so when the code was saved with another key" do
    stub_wom(200, %{})
    event = with_competition()

    # The same cipher and tag, which is what a replaced CLOAK_KEY looks like.
    {:ok, encrypted} =
      Cloak.Ciphers.AES.GCM.encrypt(:erlang.term_to_binary(@code),
        tag: "AES.GCM.V1",
        key: :crypto.strong_rand_bytes(32),
        iv_length: 12
      )

    Repo.query!("UPDATE events SET encrypted_wom_verification_code = $1", [
      Base.encode64(encrypted)
    ])

    assert {{:cancel, :unreadable_code}, log} = refresh(event_again(event))
    assert log =~ "another CLOAK_KEY"
    refute_received {:wom, _method, _path, _body}
  end

  defp event_again(event), do: Yabet.Bingo.get_event!(event.id)

  test "gives up on a wrong code, and says where to change it" do
    stub_wom(403, %{"message" => "Incorrect verification code."})

    assert {{:cancel, {:wrong_code, 12_345}}, log} = refresh(with_competition())
    assert log =~ "[warning]"
    assert log =~ "not the right one"
  end

  test "is not alarmed when there is nobody to update" do
    stub_wom(400, %{"message" => "This competition has no outdated participants"})

    assert {{:cancel, {:bad_request, 12_345}}, log} = refresh(with_competition())
    assert log =~ "no outdated participants"
    refute log =~ "[warning]"
  end

  test "gives up when the competition no longer exists" do
    stub_wom(404, %{"message" => "Competition not found."})
    assert {{:cancel, {:not_found, 12_345}}, _log} = refresh(with_competition())
  end

  test "fails, so Oban retries, when WOM is rate limiting or down" do
    stub_wom(429, %{"message" => "Too many requests."})
    assert {{:error, {:rate_limited, _message}}, _log} = refresh(with_competition())

    stub_wom(503, %{"message" => "Service unavailable."})
    assert {{:error, {:server_error, 503, _message}}, _log} = refresh(with_competition())
  end

  test "every event being played gets a job of its own, without the code in it" do
    first = with_competition()
    second = with_competition(%{wom_competition_id: 678, status: :open})

    event()
    with_competition(%{status: :draft})
    with_competition(%{status: :finished})
    with_competition(%{ends_at: DateTime.add(DateTime.utc_now(), -1, :hour)})

    assert :ok = perform_job(UpdateCompetitionDispatchWorker, %{})

    args = [worker: UpdateCompetitionWorker] |> all_enqueued() |> Enum.map(& &1.args)
    assert Enum.sort(args) == Enum.sort([%{"event_id" => first.id}, %{"event_id" => second.id}])
  end
end
