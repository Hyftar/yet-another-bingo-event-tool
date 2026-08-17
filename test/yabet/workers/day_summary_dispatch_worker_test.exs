defmodule Yabet.Workers.DaySummaryDispatchWorkerTest do
  use ExUnit.Case, async: false
  use Oban.Testing, repo: Yabet.Repo

  alias Yabet.Repo
  alias Yabet.Schemas.Player
  alias Yabet.Schemas.Team
  alias Yabet.Workers.DaySummaryDispatchWorker
  alias Yabet.Workers.DaySummaryWorker

  @webhook "https://discord.example/api/webhooks/test"

  setup do
    :ok = Ecto.Adapters.SQL.Sandbox.checkout(Repo)

    System.put_env("DISCORD_WEBHOOK_URL", @webhook)
    on_exit(fn -> System.delete_env("DISCORD_WEBHOOK_URL") end)

    # Any post attempt is a failure: the dispatcher must only enqueue.
    Req.Test.stub(DaySummaryWorker, fn _conn ->
      flunk("the dispatch worker must not post to Discord")
    end)

    :ok
  end

  defp insert_team(name, usernames) do
    team = Repo.insert!(%Team{team_name: name})
    Enum.each(usernames, &Repo.insert!(%Player{username: &1, team_id: team.id}))
    team
  end

  test "enqueues one summary job per team" do
    a = insert_team("Team A", ["zezima"])
    b = insert_team("Team B", ["lynx titan"])
    c = insert_team("Team C", [])

    assert :ok = perform_job(DaySummaryDispatchWorker, %{})

    for team <- [a, b, c] do
      assert_enqueued(worker: DaySummaryWorker, args: %{team_id: team.id})
    end

    assert length(all_enqueued(worker: DaySummaryWorker)) == 3
    refute_enqueued(worker: DaySummaryDispatchWorker)
  end

  test "enqueues nothing when there are no teams" do
    assert :ok = perform_job(DaySummaryDispatchWorker, %{})
    assert all_enqueued() == []
  end

  test "does not enqueue anything when the webhook is missing" do
    System.delete_env("DISCORD_WEBHOOK_URL")
    insert_team("Team A", ["zezima"])

    assert {:error, {:missing_env, "DISCORD_WEBHOOK_URL"}} =
             perform_job(DaySummaryDispatchWorker, %{})

    assert all_enqueued() == []
  end
end
