defmodule Yabet.Repo.Migrations.AddTeamToPlayers do
  use Ecto.Migration

  def change do
    alter table(:players) do
      add :team_id, references(:teams, on_delete: :nilify_all)
    end

    create index(:players, [:team_id])
  end
end
