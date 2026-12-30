defmodule Yabet.Bingo.Changes.StampBoardUpdateSchedule do
  @moduledoc """
  Notes when the schedule of the board updates last changed, so that a new one does not
  go looking for updates it has missed. `:also` names attributes that count as part of
  the schedule on top of the usual ones, such as a channel that has only just been given.

  Not atomic: only a changeset built from the record knows that a submitted value is
  the one it already had, and the settings form submits all of them every time.
  """

  use Ash.Resource.Change

  @schedule [:board_updates, :board_updates_cron, :board_updates_timezone]

  @impl Ash.Resource.Change
  def change(changeset, opts, _context) do
    if Enum.any?(
         @schedule ++ Keyword.get(opts, :also, []),
         &Ash.Changeset.changing_attribute?(changeset, &1)
       ) do
      Ash.Changeset.force_change_attribute(changeset, :board_updates_since, DateTime.utc_now())
    else
      changeset
    end
  end
end
