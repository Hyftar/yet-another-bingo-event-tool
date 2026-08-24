defmodule Yabet.Accounts.Changes.GenerateInvitationToken do
  @moduledoc """
  Mints the invitation's token, stores its hash, and hands the raw value back in
  action metadata.

  Metadata rather than an attribute, because there is nowhere to persist it: the
  point of hashing is that the raw token exists only in the recipient's link. The
  caller gets exactly one chance to read `invitation.__metadata__.token`.
  """

  use Ash.Resource.Change

  alias Yabet.Accounts.Invitation

  @impl Ash.Resource.Change
  def change(changeset, _opts, _context) do
    token =
      Invitation.token_bytes()
      |> :crypto.strong_rand_bytes()
      # URL-safe and unpadded, so it can sit in a path segment untouched.
      |> Base.url_encode64(padding: false)

    lifetime_days = Ash.Changeset.get_argument(changeset, :lifetime_days)

    changeset
    |> Ash.Changeset.force_change_attribute(:token_hash, Invitation.hash_token(token))
    |> Ash.Changeset.force_change_attribute(
      :expires_at,
      DateTime.add(DateTime.utc_now(), lifetime_days, :day)
    )
    |> Ash.Changeset.after_action(fn _changeset, invitation ->
      {:ok, Ash.Resource.put_metadata(invitation, :token, token)}
    end)
  end
end
