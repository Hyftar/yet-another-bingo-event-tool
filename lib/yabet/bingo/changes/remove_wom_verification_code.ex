defmodule Yabet.Bingo.Changes.RemoveWomVerificationCode do
  @moduledoc """
  Forgets the saved verification code when `remove_wom_verification_code` is set, unless
  a new one is given along with it.

  Written as an atomic update because Ash leaves out a plain one that sets `nil` over
  `nil`, going by a record that may have been read before somebody else saved a code.
  """

  use Ash.Resource.Change

  @impl Ash.Resource.Change
  def change(changeset, _opts, _context) do
    if Ash.Changeset.get_argument(changeset, :remove_wom_verification_code) &&
         is_nil(Ash.Changeset.get_argument(changeset, :wom_verification_code)) do
      Ash.Changeset.atomic_update(changeset, :encrypted_wom_verification_code, nil)
    else
      changeset
    end
  end
end
