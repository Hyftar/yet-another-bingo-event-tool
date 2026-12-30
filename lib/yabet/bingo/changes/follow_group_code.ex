defmodule Yabet.Bingo.Changes.FollowGroupCode do
  @moduledoc """
  Uses a new code for the group on its competition as well.

  Wise Old Man goes by the group's code for everything the group has, so after the clan
  has changed it, the one saved for the competition is no good anymore. A code given for
  the competition itself goes first.
  """

  use Ash.Resource.Change

  alias Yabet.Bingo.Event
  alias Yabet.Bingo.EventCompetition

  @impl Ash.Resource.Change
  def change(changeset, _opts, _context) do
    # In a hook, so that the code does not end up in the field of the form this is for. And
    # read here already, since it is gone from the changeset once it is encrypted.
    code = Ash.Changeset.get_argument(changeset, :wom_group_verification_code)
    own = Ash.Changeset.get_argument(changeset, :wom_verification_code)
    remove? = Ash.Changeset.get_argument(changeset, :remove_wom_verification_code)

    if code && is_nil(own) && not remove? do
      Ash.Changeset.before_action(changeset, fn changeset ->
        if same_group?(changeset),
          do:
            changeset
            |> AshCloak.encrypt_and_set(:wom_verification_code, code)
            |> AshCloak.encrypt_and_set(:wom_created_verification_code, code),
          else: changeset
      end)
    else
      changeset
    end
  end

  # Going by the event as it is now: the form may be older than the competition.
  defp same_group?(changeset) do
    event = Map.merge(Ash.get!(Event, changeset.data.id), changeset.attributes)

    event.wom_group_id != nil and event.wom_group_id == event.wom_created_group_id and
      EventCompetition.managed?(event)
  end
end
