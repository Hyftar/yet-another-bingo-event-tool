defmodule Yabet.Workers.DaySummaryDispatchWorkerTest do
  use ExUnit.Case, async: false
  use Oban.Testing, repo: Yabet.Repo

  alias Yabet.Repo
  alias Yabet.Schemas.Player
  alias Yabet.Schemas.Team
  alias Yabet.Workers.DaySummaryDispatchWorker
  alias Yabet.Workers.DaySummaryWorker

  setup do
    :ok = Ecto.Adapters.SQL.Sandbox.checkout(Repo)

    # Teams belong to an event now, so one has to exist for them to point at.
    event = Yabet.Bingo.create_event!(%{name: "Test Bingo", status: :running})

    # Any post attempt is a failure: the dispatcher must only enqueue.
    Req.Test.stub(DaySummaryWorker, fn _conn ->
      flunk("the dispatch worker must not post to Discord")
    end)

    %{event: event}
  end

  defp insert_team(event, name, usernames, webhook_url) do
    team = Repo.insert!(%Team{team_name: name, webhook_url: webhook_url, event_id: event.id})
    Enum.each(usernames, &Repo.insert!(%Player{username: &1, team_id: team.id}))
    team
  end

  test "enqueues one summary job per team with a webhook url", %{event: event} do
    a = insert_team(event, "Team A", ["zezima"], "https://discord.example/api/webhooks/a")
    b = insert_team(event, "Team B", ["lynx titan"], "https://discord.example/api/webhooks/b")
    c = insert_team(event, "Team C", [], "https://discord.example/api/webhooks/c")

    assert :ok = perform_job(DaySummaryDispatchWorker, %{})

    for team <- [a, b, c] do
      assert_enqueued(worker: DaySummaryWorker, args: %{team_id: team.id})
    end

    assert length(all_enqueued(worker: DaySummaryWorker)) == 3
    refute_enqueued(worker: DaySummaryDispatchWorker)
  end

  test "skips teams without a webhook url", %{event: event} do
    notified = insert_team(event, "Team A", ["zezima"], "https://discord.example/api/webhooks/a")
    no_webhook = insert_team(event, "Team B", ["lynx titan"], nil)
    blank_webhook = insert_team(event, "Team C", ["woox"], "")

    assert :ok = perform_job(DaySummaryDispatchWorker, %{})

    assert_enqueued(worker: DaySummaryWorker, args: %{team_id: notified.id})
    refute_enqueued(worker: DaySummaryWorker, args: %{team_id: no_webhook.id})
    refute_enqueued(worker: DaySummaryWorker, args: %{team_id: blank_webhook.id})
    assert length(all_enqueued(worker: DaySummaryWorker)) == 1
  end

  test "enqueues nothing when no team has a webhook url", %{event: event} do
    insert_team(event, "Team A", ["zezima"], nil)

    assert :ok = perform_job(DaySummaryDispatchWorker, %{})
    assert all_enqueued() == []
  end

  test "enqueues nothing when there are no teams", %{event: _event} do
    assert :ok = perform_job(DaySummaryDispatchWorker, %{})
    assert all_enqueued() == []
  end
end
