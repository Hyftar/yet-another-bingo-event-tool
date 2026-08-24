defmodule Yabet.Accounts.Changes.RefuseUnlessNoAdmins do
  @moduledoc """
  Refuses the action if any admin account already exists.

  Guards `:bootstrap_admin`, which sidesteps both the invitation requirement and
  the password length rule. That is safe on an empty database -- there is nobody
  to attack yet -- and unacceptable on a populated one, where it would be a way to
  mint an admin with a weak password and no invitation.

  Checked here rather than only in the seed script so the guarantee holds however
  the action is reached, including from a console.
  """

  use Ash.Resource.Change

  alias Yabet.Accounts.User

  @impl Ash.Resource.Change
  def change(changeset, _opts, _context) do
    Ash.Changeset.before_action(changeset, fn changeset ->
      if User.count!() == 0 do
        changeset
      else
        Ash.Changeset.add_error(changeset,
          field: :base,
          message:
            "cannot be used: admin accounts already exist. New admins are created from an " <>
              "invitation."
        )
      end
    end)
  end
end
