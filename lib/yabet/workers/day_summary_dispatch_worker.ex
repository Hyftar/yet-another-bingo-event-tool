defmodule Yabet.Workers.DaySummaryDispatchWorker do
  @moduledoc """
  Enqueues one `Yabet.Workers.DaySummaryWorker` job per team.

  This is the job to schedule for the daily standings:

      Oban.insert(Yabet.Workers.DaySummaryDispatchWorker.new(%{}))

  It posts nothing itself. Splitting the work this way means a team whose WOM
  lookup or Discord post fails is retried on its own, rather than re-sending the
  summaries of every team that already succeeded.

  Teams without a `webhook_url` have nowhere to be notified and are skipped.
  """

  use Oban.Worker, queue: :default, max_attempts: 3

  alias Yabet.Repo
  alias Yabet.Schemas.Team
  alias Yabet.Workers.DaySummaryWorker

  import Ecto.Query

  require Logger

  @impl Oban.Worker
  def perform(%Oban.Job{}) do
    Logger.info("DaySummaryDispatchWorker: scheduling summary jobs ...")

    {notifiable, skipped} =
      from(t in Team, select: {t.id, t.webhook_url})
      |> Repo.all()
      |> Enum.split_with(fn {_id, webhook_url} -> notifiable?(webhook_url) end)

    # Logged rather than dropped silently, so a team missing its webhook does not
    # quietly stop receiving summaries.
    if skipped != [] do
      Logger.info(
        "DaySummaryDispatchWorker: skipping #{length(skipped)} team(s) without a webhook_url: " <>
          "#{inspect(Enum.map(skipped, &elem(&1, 0)))}"
      )
    end

    notifiable
    |> Enum.map(fn {id, _webhook_url} -> DaySummaryWorker.new(%{team_id: id}) end)
    |> Oban.insert_all()

    :ok
  end

  defp notifiable?(webhook_url), do: is_binary(webhook_url) and webhook_url != ""
end
