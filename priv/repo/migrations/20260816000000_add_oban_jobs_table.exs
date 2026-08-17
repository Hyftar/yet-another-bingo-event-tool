defmodule Yabet.Repo.Migrations.AddObanJobsTable do
  use Ecto.Migration

  def up do
    Oban.Migration.up(version: 14)
  end

  # Rolling back to version 1 leaves the base tables intact. Use `version: 0`
  # to drop everything Oban created.
  def down do
    Oban.Migration.down(version: 0)
  end
end
