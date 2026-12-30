defmodule Yabet.Bingo.Changes.RememberRegistration do
  @moduledoc """
  Keeps a `Yabet.Bingo.PastRegistration` of a registration that is being deleted.

  In the same transaction, so there is never one without the other. A participant
  from before registration went through Discord has no Discord user to remember.
  """

  use Ash.Resource.Change

  alias Yabet.Bingo.Participant
  alias Yabet.Bingo.PastRegistration

  @impl Ash.Resource.Change
  def change(changeset, _opts, context) do
    Ash.Changeset.after_action(changeset, fn changeset, registration ->
      opts = Ash.Context.to_opts(context)

      with {:ok, participant} <- Ash.get(Participant, changeset.data.participant_id, opts),
           {:ok, _remembered} <- remember(participant, changeset.data, opts) do
        {:ok, registration}
      end
    end)
  end

  defp remember(%{discord_user_id: nil}, _registration, _opts), do: {:ok, nil}

  defp remember(participant, registration, opts) do
    PastRegistration
    |> Ash.Changeset.for_create(
      :remember,
      %{
        event_id: registration.event_id,
        osrs_account_id: registration.osrs_account_id,
        discord_user_id: participant.discord_user_id,
        discord_username: participant.discord_username,
        registered_at: registration.registered_at
      },
      opts
    )
    |> Ash.create()
  end
end
