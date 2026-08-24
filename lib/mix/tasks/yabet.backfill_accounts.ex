defmodule Mix.Tasks.Yabet.BackfillAccounts do
  @shortdoc "Links legacy participants to OSRS accounts resolved from WOM"

  @moduledoc """
  Runs `Yabet.Osrs.Backfill.run/1`.

  Talks to the real Wise Old Man API, one request per legacy player, so it is
  slow and rate limited. Safe to re-run: it skips participants that already have
  an account.

      direnv exec . mix yabet.backfill_accounts

  """

  use Mix.Task

  @requirements ["app.start"]

  @impl Mix.Task
  def run(_args) do
    {:ok, tally} = Yabet.Osrs.Backfill.run()

    Mix.shell().info("""

    linked:  #{tally.linked}
    skipped: #{tally.skipped}
    failed:  #{length(tally.failed)}\
    """)

    Enum.each(tally.failed, fn {username, reason} ->
      Mix.shell().error("  #{username}: #{inspect(reason)}")
    end)
  end
end
