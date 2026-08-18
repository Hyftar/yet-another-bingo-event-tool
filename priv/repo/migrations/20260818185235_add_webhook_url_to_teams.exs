defmodule Yabet.Repo.Migrations.AddWebhookUrlToTeams do
  use Ecto.Migration

  def change do
    alter table(:teams) do
      add(:webhook_url, :string, null: true)
    end
  end
end
