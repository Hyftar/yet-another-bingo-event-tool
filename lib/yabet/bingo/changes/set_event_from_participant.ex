defmodule Yabet.Bingo.Changes.SetEventFromParticipant do
  @moduledoc """
  Fills `event_id` in from the participant.

  Callers never pass `event_id`. It is denormalized onto `participant_accounts`
  purely so the database can enforce one-account-per-event, and letting a caller
  set it would be the one way to get it wrong. The composite foreign key would
  reject a mismatch anyway, but deriving it means that never comes up.

  No lock: this is for `:adopt`, which runs inside a merge that has already taken
  the rows it is moving. `Yabet.Bingo.Changes.EnforceAccountCap` is the locking
  variant used by ordinary registration.
  """

  use Ash.Resource.Change

  require Ash.Query

  @impl Ash.Resource.Change
  def change(changeset, _opts, context) do
    Ash.Changeset.before_action(changeset, fn changeset ->
      with {:ok, participant_id} <-
             Ash.Changeset.fetch_argument_or_change(changeset, :participant_id),
           {:ok, participant} <- fetch_participant(participant_id, context) do
        Ash.Changeset.force_change_attribute(changeset, :event_id, participant.event_id)
      else
        :error ->
          changeset

        {:error, :not_found} ->
          Ash.Changeset.add_error(changeset, field: :participant_id, message: "does not exist")
      end
    end)
  end

  defp fetch_participant(participant_id, context) do
    Yabet.Bingo.Participant
    |> Ash.Query.filter(id == ^participant_id)
    |> Ash.read_one!(Ash.Context.to_opts(context))
    |> case do
      nil -> {:error, :not_found}
      participant -> {:ok, participant}
    end
  end
end
