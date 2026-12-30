defmodule Yabet.Workers.ChannelJob do
  @moduledoc """
  How the jobs about a team's Discord channel end when Discord would not have it.

  Gives up right away on what a retry cannot change, and lets the admins looking at the
  event know once it has given up.
  """

  alias Yabet.Bingo.RosterNotifier
  alias Yabet.Bingo.Team
  alias Yabet.Discord.Failure

  require Logger

  @spec failed(Oban.Job.t(), Team.t(), term()) :: {:cancel, term()} | {:error, term()}
  def failed(job, team, reason) do
    retry? = Failure.temporary?(reason)

    if not retry? or job.attempt >= job.max_attempts do
      Logger.warning("#{job.worker} gave up on team #{team.id}: #{inspect(reason)}")
      RosterNotifier.broadcast_channel_failure(team, Failure.kind(reason))
    end

    if retry?, do: {:error, reason}, else: {:cancel, reason}
  end
end
