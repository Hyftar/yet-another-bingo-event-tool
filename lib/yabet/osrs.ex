defmodule Yabet.Osrs do
  @moduledoc """
  The Wise Old Man mirror: OSRS accounts, the names they have held, and the stat
  snapshots we have pulled.

  Nothing in here is scoped to a bingo. An account, its name history and its
  snapshots outlive any single event and are shared across all of them, which is
  the seam between this domain and `Yabet.Bingo`.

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

  resources do
    resource Yabet.Osrs.Account do
      define :get_account, action: :read, get_by: [:id]
      define :get_account_by_wom_id, action: :read, get_by: [:wom_player_id]
      define :list_accounts, action: :read
    end

    resource Yabet.Osrs.AccountName do
      define :list_names, action: :read
      define :name_at, action: :at, args: [:username, :as_of]
      define :names_for_account, action: :for_account, args: [:osrs_account_id]
    end

    resource Yabet.Osrs.AccountSnapshot do
      define :snapshot_at, action: :at, args: [:osrs_account_id, :as_of]
      define :list_snapshots, action: :for_account, args: [:osrs_account_id]
    end
  end
end
