defmodule Yabet.Repo do
  @moduledoc """
  The one Ecto repo, wired up as an `AshPostgres.Repo`.

  `AshPostgres.Repo` is a superset of `Ecto.Repo`: plain Ecto queries, the
  existing schemas under `Yabet.Schemas` and Oban all keep working, while Ash
  resources gain the Postgres data layer.
  """

  use AshPostgres.Repo, otp_app: :yabet

  @doc """
  Postgres extensions Ash is allowed to assume are present.

  `ash-functions` installs the helper functions Ash uses for atomic updates.

  `btree_gist` is what lets the temporal tables (`Yabet.Osrs.AccountName`,
  `Yabet.Osrs.AccountSnapshot`) declare `EXCLUDE USING gist (osrs_account_id
  WITH =, tstzrange(...) WITH &&)`. A GiST index cannot do equality on a uuid on
  its own; this extension is what adds that operator class.

  `citext` backs `Yabet.Accounts.User.username`, so signing in as "Admin" finds
  the account created as "admin". Doing it in the column type rather than by
  lowercasing on the way in matters because `ash_authentication` builds the
  sign-in query itself, and there is no hook to normalize the argument first.
  """
  @impl AshPostgres.Repo
  def installed_extensions do
    ["ash-functions", "btree_gist", "citext"]
  end

  @doc """
  The oldest Postgres version this app has to run against.

  The nix shell ships Postgres 16 and `infra/db.dockerfile` builds on
  `postgres:17`, so 16 is the floor both satisfy.
  """
  @impl AshPostgres.Repo
  def min_pg_version do
    %Version{major: 16, minor: 0, patch: 0}
  end
end
