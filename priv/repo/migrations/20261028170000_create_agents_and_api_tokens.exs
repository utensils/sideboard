defmodule Sideboard.Repo.Migrations.CreateAgentsAndApiTokens do
  use Ecto.Migration

  def change do
    create table(:agents) do
      add :org_id, references(:organizations, on_delete: :delete_all), null: false
      add :user_id, references(:users, on_delete: :delete_all), null: false
      add :name, :string, null: false
      add :kind, :string, null: false
      add :last_seen_at, :utc_datetime

      timestamps(type: :utc_datetime)
    end

    create index(:agents, [:org_id])
    create index(:agents, [:user_id])

    create table(:api_tokens) do
      add :org_id, references(:organizations, on_delete: :delete_all), null: false
      add :user_id, references(:users, on_delete: :delete_all), null: false
      add :agent_id, references(:agents, on_delete: :delete_all), null: false
      add :name, :string, null: false
      add :token_hash, :binary, null: false
      add :token_prefix, :string, null: false
      add :scopes, {:array, :string}, null: false, default: []
      add :last_used_at, :utc_datetime
      add :expires_at, :utc_datetime
      add :revoked_at, :utc_datetime

      timestamps(type: :utc_datetime)
    end

    create unique_index(:api_tokens, [:token_hash])
    create index(:api_tokens, [:org_id, :user_id])

    alter table(:artifact_versions) do
      add :author_agent_id, references(:agents, on_delete: :nilify_all)
    end
  end
end
