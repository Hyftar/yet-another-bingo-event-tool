defmodule Yabet.Workers.DaySummaryDispatchWorker do
  @moduledoc """
  Enqueues one `Yabet.Workers.DaySummaryWorker` job per team.

  This is the job to schedule for the daily standings:

      Oban.insert(Yabet.Workers.DaySummaryDispatchWorker.new(%{}))

  It posts nothing itself. Splitting the work this way means a team whose WOM
  lookup or Discord post fails is retried on its own, rather than re-sending the
  summaries of every team that already succeeded.
  """

  use Oban.Worker, queue: :default, max_attempts: 3

  alias Yabet.Repo
  alias Yabet.Schemas.Team
  alias Yabet.Workers.DaySummaryWorker

  import Ecto.Query

  @impl Oban.Worker
  def perform(%Oban.Job{}) do
    # Checked up front so a missing webhook fails this one job, instead of
    # fanning out into a job per team that is guaranteed to fail three times.
    with {:ok, _webhook_url} <- DaySummaryWorker.webhook_url() do
      Team
      |> select([t], t.id)
      |> Repo.all()
      |> Enum.map(&DaySummaryWorker.new(%{team_id: &1}))
      |> Oban.insert_all()

      :ok
    end
  end
end
