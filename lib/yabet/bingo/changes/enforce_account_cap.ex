defmodule Yabet.Bingo.Changes.EnforceAccountCap do
  @moduledoc """
  Registers an account against a participant without exceeding the event's
  `max_accounts_per_participant`.

  Does three things in one `before_action`, deliberately together rather than
  split across a change and a validation:

    1. Takes `SELECT ... FOR UPDATE` on the participant row.
    2. Derives `event_id` from it, so a caller cannot set it wrong.
    3. Counts existing registrations and refuses if the cap is already met.

  The lock is what makes step 3 correct. Counting and then inserting races: under
  a cap of two, two concurrent registrations can both see one free slot and both
  succeed. Locking the participant first serializes them. Keeping all three steps
  in one hook also means nothing depends on the order Ash runs change hooks in.

  A `nil` cap means unlimited and skips the count entirely.
  """

  use Ash.Resource.Change

  require Ash.Query

  @impl Ash.Resource.Change
  def change(changeset, _opts, context) do
    Ash.Changeset.before_action(changeset, fn changeset ->
      opts = Ash.Context.to_opts(context)

      case Ash.Changeset.fetch_argument_or_change(changeset, :participant_id) do
        {:ok, participant_id} ->
          case lock_participant(participant_id, opts) do
            nil ->
              Ash.Changeset.add_error(changeset,
                field: :participant_id,
                message: "does not exist"
              )

            participant ->
              changeset
              |> Ash.Changeset.force_change_attribute(:event_id, participant.event_id)
              |> check_cap(participant, opts)
          end

        :error ->
          changeset
      end
    end)
  end

  defp lock_participant(participant_id, opts) do
    Yabet.Bingo.Participant
    |> Ash.Query.filter(id == ^participant_id)
    |> Ash.Query.lock(:for_update)
    |> Ash.Query.load(:event)
    |> Ash.read_one!(opts)
  end

  defp check_cap(changeset, %{event: %{max_accounts_per_participant: nil}}, _opts) do
    changeset
  end

  defp check_cap(changeset, participant, opts) do
    cap = participant.event.max_accounts_per_participant
    registered = count_registered(participant.id, opts)

    if registered >= cap do
      Ash.Changeset.add_error(changeset, field: :osrs_account_id, message: cap_message(cap))
    else
      changeset
    end
  end

  defp count_registered(participant_id, opts) do
    Yabet.Bingo.ParticipantAccount
    |> Ash.Query.filter(participant_id == ^participant_id)
    |> Ash.count!(opts)
  end

  defp cap_message(1), do: "cannot be added: this event allows one account per participant"
  defp cap_message(cap), do: "cannot be added: this event allows #{cap} accounts per participant"
end
