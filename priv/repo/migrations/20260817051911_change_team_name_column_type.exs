defmodule Yabet.Repo.Migrations.ChangeTeamNameColumnType do
  use Ecto.Migration

  def change do
    alter table(:teams) do
      modify(:team_name, :string, size: 255, null: false)
    end
  end
end
