defmodule Yabet.Accounts.Changes.RedeemInvitation do
  @moduledoc """
  Spends the invitation that authorises this account, in the same transaction
  that creates it.

  ## Order

  The invitation is redeemed in `before_action`, before the user row is written.
  That ordering is the point: create the user first and redeem after, and two
  requests racing on one token both create an account, with only the second
  redemption failing -- by which time the extra admin exists. Redeeming first
  means the loser of the race never reaches an insert.

  If the insert then fails on its own merits (a taken username, a short password),
  the surrounding transaction rolls the redemption back too, so the link still
  works. That is why a rejected attempt does not burn the invitation.

  ## Why a bulk update

  `Ash.bulk_update/4` over a filtered query, rather than loading the invitation
  and updating it. A `filter` on the `:redeem` action would look equivalent and is
  not: Ash applies an action filter when it loads the record, so updating a record
  already in hand skips the condition entirely and a spent invitation redeems
  again. Running it as `UPDATE ... WHERE accepted_at IS NULL` puts the check in the
  database, under the row lock, where a concurrent redemption cannot slip past it.
  """

  use Ash.Resource.Change

  alias Yabet.Accounts.Invitation

  require Ash.Query

  @impl Ash.Resource.Change
  def change(changeset, _opts, _context) do
    changeset
    |> Ash.Changeset.before_action(&redeem/1)
    |> Ash.Changeset.after_action(&record_acceptance/2)
  end

  defp redeem(changeset) do
    case Ash.Changeset.get_argument(changeset, :invitation_token) do
      token when is_binary(token) and token != "" ->
        spend(changeset, token)

      _missing ->
        invalid(changeset, "is required")
    end
  end

  defp spend(changeset, token) do
    hash = Invitation.hash_token(token)

    result =
      Invitation
      |> Ash.Query.filter(token_hash == ^hash and is_nil(accepted_at) and expires_at > now())
      |> Ash.bulk_update(:redeem, %{},
        strategy: :atomic,
        return_records?: true,
        return_errors?: true,
        authorize?: false
      )

    case result do
      %Ash.BulkResult{status: :success, records: [invitation]} ->
        Ash.Changeset.put_context(changeset, :invitation, invitation)

      # No row matched: unknown token, already redeemed, or expired. All three are
      # one message, because telling someone which would only help them probe.
      %Ash.BulkResult{records: records} when records in [[], nil] ->
        invalid(changeset, "is not valid, or has already been used")

      _unexpected ->
        invalid(changeset, "could not be checked")
    end
  end

  defp invalid(changeset, message) do
    Ash.Changeset.add_error(changeset, field: :invitation_token, message: message)
  end

  # The user's id only exists once the insert has run, so the link between
  # invitation and account is written here. The invitation is already spent by
  # this point; this only records who spent it.
  defp record_acceptance(changeset, user) do
    case changeset.context do
      %{invitation: invitation} ->
        invitation
        |> Ash.Changeset.for_update(:record_acceptance, %{accepted_by_id: user.id},
          authorize?: false
        )
        |> Ash.update!()

        {:ok, user}

      _no_invitation ->
        {:ok, user}
    end
  end
end
