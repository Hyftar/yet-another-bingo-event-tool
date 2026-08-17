defmodule Yabet.Repo.Migrations.CreateCoreTables do
  use Ecto.Migration

  def change do
    create table(:teams) do
      add :team_name, :string, size: 50, null: false
    end

    create table(:players) do
      add :username, :string, size: 30, null: false
      add :last_updated_at, :utc_datetime
    end

    create table(:metrics) do
      add :metric_name, :string, size: 25, null: false
      add :target, :integer, null: false
    end
  end
end
