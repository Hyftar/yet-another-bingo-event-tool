defmodule Yabet.Bingo.Changes.SyncChannelAccess do
  @moduledoc """
  Lets a player into the Discord channel of the team they join, and out of the one they
  leave, through `Yabet.Workers.SyncChannelAccessWorker`.

  Withdrawing counts as leaving. The jobs are queued in the transaction of the change, so
  they neither run for one that is rolled back nor get lost after one that is not.
  """

  use Ash.Resource.Change

  alias Yabet.Bingo.Participant
  alias Yabet.Bingo.TeamChannel

  @impl Ash.Resource.Change
  def change(changeset, _opts, _context) do
    if changeset.action_type == :create or
         Ash.Changeset.changing_attribute?(changeset, :team_id) or
         Ash.Changeset.changing_attribute?(changeset, :status) do
      changeset
      |> Ash.Changeset.before_action(&lock_teams/1)
      |> Ash.Changeset.after_action(fn changeset, participant ->
        TeamChannel.sync_member(changeset.context.channel_teams, participant)
        {:ok, participant}
      end)
    else
      changeset
    end
  end

  # Before the participant is touched, like everything else that takes both. The team
  # they leave is read again, as the page this comes from may be behind.
  defp lock_teams(changeset) do
    teams =
      TeamChannel.lock([
        current_team(changeset),
        Ash.Changeset.get_attribute(changeset, :team_id)
      ])

    Ash.Changeset.put_context(changeset, :channel_teams, teams)
  end

  defp current_team(%{action_type: :create}), do: nil

  defp current_team(%{data: %{id: id}}) do
    case Ash.get!(Participant, id, not_found_error?: false) do
      nil -> nil
      participant -> participant.team_id
    end
  end
end
