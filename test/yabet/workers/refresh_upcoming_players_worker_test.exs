defmodule Yabet.Workers.RefreshUpcomingPlayersWorkerTest do
  use Yabet.DataCase, async: true
  use Oban.Testing, repo: Yabet.Repo

  alias Yabet.Bingo
  alias Yabet.Workers.RefreshAccountWorker
  alias Yabet.Workers.RefreshUpcomingPlayersWorker

  import Yabet.Fixtures

  defp upcoming(weight, attrs \\ %{}) do
    starts_at = DateTime.add(DateTime.utc_now(), 5, :day)

    %{status: :open, starts_at: starts_at}
    |> Map.merge(attrs)
    |> event()
    |> Bingo.configure_balancing!(%{balance_activity_weight: weight})
  end

  test "only for events ahead that balance on activity, and each account once" do
    [one, two] = [upcoming(5), upcoming(1)]
    player = player_with_stats(one)
    [%{id: shared}] = Ash.load!(player, :accounts).accounts
    {:ok, _} = Bingo.register_account(participant(two).id, shared)

    player_with_stats(upcoming(0))
    player_with_stats(upcoming(5, %{status: :draft}))
    player_with_stats(upcoming(5, %{starts_at: DateTime.add(DateTime.utc_now(), -1, :day)}))

    assert :ok = perform_job(RefreshUpcomingPlayersWorker, %{})
    assert [%{args: %{"osrs_account_id" => ^shared}}] = all_enqueued(worker: RefreshAccountWorker)
  end
end
