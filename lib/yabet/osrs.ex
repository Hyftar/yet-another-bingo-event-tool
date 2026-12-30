defmodule Yabet.Osrs do
  @moduledoc """
  The Wise Old Man mirror: OSRS accounts, the names they have held, and the stat
  snapshots we have pulled.

  Nothing in here is scoped to a bingo. An account, its name history and its
  snapshots outlive any single event and are shared across all of them, which is
  the seam between this domain and `Yabet.Bingo`.

  `Yabet.Osrs.Item` is the odd one out: it mirrors the OSRS Wiki rather than WOM,
  and is only ever refreshed by hand. See `Yabet.Osrs.Items.Import`. Its icons are in
  `Yabet.Osrs.ItemImage`, saved as they are needed. See `Yabet.Osrs.ImageStore`.

  Two of these resources are temporal tables:

    * `Yabet.Osrs.AccountName` answers "what was this account called at time T",
      which is how a submission naming an RSN is matched to an account that has
      since renamed.
    * `Yabet.Osrs.AccountSnapshot` answers "what were this account's stats at
      time T", which is how an admin tells a fresh screenshot from an old one.

  Neither feeds scoring. The board is still scored from WOM competition gains in
  `Yabet.BingoTools.MetricSummarizer`; these tables exist to validate and to keep
  us off the WOM API for anything we have already fetched.
  """

  use Ash.Domain

  import Ecto.Query, only: [from: 2]

  require Ash.Query

  resources do
    resource Yabet.Osrs.Item do
      define :get_item, action: :read, get_by: [:id]
      define :search_items, action: :search, args: [:query]
      define :browse_items, action: :browse
      define :list_items_named, action: :named, args: [:name]
    end

    resource Yabet.Osrs.ItemImage do
      # `nil` for one nobody has asked for yet. See `Yabet.Osrs.ImageStore`.
      define :get_item_image, action: :read, get_by: [:file_name], not_found_error?: false
      define :save_item_image, action: :save
      define :save_item_image_failure, action: :save_failure
    end

    resource Yabet.Osrs.Account do
      define :get_account, action: :read, get_by: [:id]
      define :get_account_by_wom_id, action: :read, get_by: [:wom_player_id]
      define :list_accounts, action: :read
    end

    resource Yabet.Osrs.AccountName do
      define :list_names, action: :read
      define :names_for_account, action: :for_account, args: [:osrs_account_id]

      # `nil` rather than an error: "nobody held that name then" is an ordinary
      # answer to a cross-check, not a failure.
      define :name_at, action: :at, args: [:username, :as_of], not_found_error?: false
    end

    resource Yabet.Osrs.AccountSnapshot do
      define :list_snapshots, action: :for_account, args: [:osrs_account_id]

      # Also `nil`-returning: an account we have only just started tracking
      # legitimately has no snapshot covering an earlier submission.
      define :snapshot_at,
        action: :at,
        args: [:osrs_account_id, :as_of],
        not_found_error?: false

      define :current_snapshot,
        action: :current,
        args: [:osrs_account_id],
        not_found_error?: false
    end
  end

  @default_grace_seconds 172_800

  @doc "The names of the collection log pages that items are on, in alphabetical order."
  @spec collection_log_tabs() :: [String.t()]
  def collection_log_tabs do
    from(item in Yabet.Osrs.Item, select: fragment("unnest(?)", item.collection_log_tabs))
    |> Yabet.Repo.all()
    |> Enum.uniq()
    |> Enum.sort()
  end

  @doc """
  Finds an account on WOM by name and records it locally.

  Returns `{:error, :not_on_hiscores}` for a name WOM cannot find even after
  asking it to look, which is how the "must exist on WOM" rule is enforced.
  See `Yabet.Osrs.Sync.register_from_wom/2`.
  """
  defdelegate register_from_wom(username, opts \\ []), to: Yabet.Osrs.Sync

  @doc "Refreshes an account and its latest snapshot from WOM in one request."
  defdelegate sync_account(account, opts \\ []), to: Yabet.Osrs.Sync

  @doc "Has WOM read an account's stats off the hiscores again, and records them."
  defdelegate refresh_account(account, opts \\ []), to: Yabet.Osrs.Sync

  @doc "Looks up on which of the last days an account was played."
  defdelegate sync_activity(account, opts \\ []), to: Yabet.Osrs.Sync

  @doc "Rebuilds an account's name history from WOM."
  defdelegate sync_name_history(account, opts \\ []), to: Yabet.Osrs.Sync

  @doc """
  Resolves an RSN seen at a point in time to the account that held it.

  This is the submission cross-check. Returns:

    * `{:exact, name}` - exactly one account held that name at `as_of`. Trust it.
    * `{:soft, names}` - no interval contains `as_of`, but one or more sit within
      the grace window either side of it. WOM's rename timestamps are when it
      *noticed* a change rather than when the change happened, so a submission
      made around a rename legitimately lands here. An admin should confirm.
    * `:no_match` - nobody we know of has held that name anywhere near then.

  `:grace_seconds` defaults to 48 hours, which is roughly the worst lag observed
  between a rename and WOM resolving it.

  ## Examples

      case Yabet.Osrs.resolve_name("zezima", submission.submitted_at) do
        {:exact, name} -> {:ok, name.osrs_account_id}
        {:soft, [name]} -> {:needs_review, name.osrs_account_id}
        {:soft, _ambiguous} -> {:needs_review, :ambiguous}
        :no_match -> {:error, :unknown_rsn}
      end

  """
  @spec resolve_name(String.t(), DateTime.t(), keyword()) ::
          {:exact, Ash.Resource.record()} | {:soft, [Ash.Resource.record()]} | :no_match
  def resolve_name(username, as_of, opts \\ []) do
    {grace, opts} = Keyword.pop(opts, :grace_seconds, @default_grace_seconds)

    # Bang variants on purpose. A database failure must not come back looking
    # like `:no_match`, which a caller would read as "this RSN is unknown" and
    # reject a perfectly good submission over.
    case name_at!(username, as_of, opts) do
      nil -> soft_match(username, as_of, grace, opts)
      name -> {:exact, name}
    end
  end

  defp soft_match(username, as_of, grace, opts) do
    case names_near(username, as_of, grace, opts) do
      [] -> :no_match
      names -> {:soft, names}
    end
  end

  defp names_near(username, as_of, grace, opts) do
    Yabet.Osrs.AccountName
    |> Ash.Query.for_read(:near, %{
      username: username,
      as_of: as_of,
      grace_seconds: grace
    })
    |> Ash.read!(opts)
  end
end
