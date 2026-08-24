defmodule Yabet.Accounts.Changes.RefuseLastAdmin do
  @moduledoc """
  Blocks the deletion that would leave no admins at all.

  Every route into the app is admin-only and the only way to create an account is
  an invitation from an existing admin. Delete the last one and there is nobody
  left who can issue an invitation, so the app is shut with no way back in short
  of opening a console against production.

  The count runs inside the delete's transaction, which is enough here: two admins
  deleting themselves at the same instant is not a scenario worth a table lock,
  and the failure mode of the check is conservative.
  """

  use Ash.Resource.Change

  alias Yabet.Accounts.User

  @impl Ash.Resource.Change
  def change(changeset, _opts, _context) do
    Ash.Changeset.before_action(changeset, fn changeset ->
      if User.count!() <= 1 do
        Ash.Changeset.add_error(changeset,
          field: :base,
          message:
            "cannot be deleted: it is the only admin account left, and nobody could sign in " <>
              "afterwards. Invite another admin first."
        )
      else
        changeset
      end
    end)
  end
end
