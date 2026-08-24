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
  TODO: add "citext" here if admin email lookups end up needing to be
  case-insensitive, and re-run `mix ash.codegen`.
  """
  @impl AshPostgres.Repo
  def installed_extensions do
    ["ash-functions"]
  end

  @doc """
  The oldest Postgres version this app has to run against.

  `infra/db.dockerfile` and the nix shell both pin Postgres 16.
  """
  @impl AshPostgres.Repo
  def min_pg_version do
    %Version{major: 16, minor: 0, patch: 0}
  end
end
