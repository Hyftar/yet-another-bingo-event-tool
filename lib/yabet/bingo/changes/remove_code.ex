defmodule Yabet.Bingo.Changes.RemoveCode do
  @moduledoc """
  Forgets a saved verification code when the argument named after it, with `remove_` in
  front, is set, unless a new one is given along with it. `:attribute` says which code.

  Written as an atomic update because Ash leaves out a plain one that sets `nil` over
  `nil`, going by a record that may have been read before somebody else saved a code.
  """

  use Ash.Resource.Change

  @impl Ash.Resource.Change
  def change(changeset, opts, _context) do
    attribute = opts[:attribute]

    if Ash.Changeset.get_argument(changeset, :"remove_#{attribute}") &&
         is_nil(Ash.Changeset.get_argument(changeset, attribute)) do
      Ash.Changeset.atomic_update(changeset, :"encrypted_#{attribute}", nil)
    else
      changeset
    end
  end
end
