defmodule Sideboard.Repo.Migrations.CreateOauth do
  use Ecto.Migration

  def change do
    # Clients are global: a CIMD client_id is a URL anyone can present, and a
    # DCR client is registered without an org.
    create table(:oauth_clients) do
      add :client_id, :text, null: false
      add :kind, :string, null: false
      add :client_name, :string, null: false
      add :client_uri, :text
      add :redirect_uris, {:array, :text}, null: false, default: []
      add :metadata, :map, null: false, default: %{}
      add :fetched_at, :utc_datetime
      add :expires_at, :utc_datetime

      timestamps(type: :utc_datetime)
    end

    create unique_index(:oauth_clients, [:client_id])

    alter table(:agents) do
      add :oauth_client_id, references(:oauth_clients, on_delete: :delete_all)
    end

    create unique_index(:agents, [:org_id, :user_id, :oauth_client_id],
             where: "oauth_client_id IS NOT NULL"
           )

    create table(:oauth_grants) do
      add :org_id, references(:organizations, on_delete: :delete_all), null: false
      add :user_id, references(:users, on_delete: :delete_all), null: false
      add :client_id, references(:oauth_clients, on_delete: :delete_all), null: false
      add :agent_id, references(:agents, on_delete: :delete_all), null: false
      add :scopes, {:array, :string}, null: false, default: []
      add :last_used_at, :utc_datetime
      add :revoked_at, :utc_datetime

      timestamps(type: :utc_datetime)
    end

    create unique_index(:oauth_grants, [:org_id, :user_id, :client_id])

    create table(:oauth_authorization_codes) do
      add :code_hash, :binary, null: false
      add :org_id, references(:organizations, on_delete: :delete_all), null: false
      add :user_id, references(:users, on_delete: :delete_all), null: false
      add :client_id, references(:oauth_clients, on_delete: :delete_all), null: false
      add :redirect_uri, :text, null: false
      add :code_challenge, :string, null: false
      add :scopes, {:array, :string}, null: false, default: []
      add :resource, :text, null: false
      add :expires_at, :utc_datetime, null: false
      add :used_at, :utc_datetime
      # Set on exchange, so replaying the code can revoke what it produced.
      add :family_id, :binary_id

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create unique_index(:oauth_authorization_codes, [:code_hash])

    create table(:oauth_tokens) do
      add :grant_id, references(:oauth_grants, on_delete: :delete_all), null: false
      add :kind, :string, null: false
      add :token_hash, :binary, null: false
      # One authorization's chain of rotated refresh tokens and their access
      # tokens. Reusing a rotated refresh token revokes the family.
      add :family_id, :binary_id, null: false
      add :scopes, {:array, :string}, null: false, default: []
      add :resource, :text, null: false
      add :expires_at, :utc_datetime, null: false
      add :used_at, :utc_datetime
      add :revoked_at, :utc_datetime

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create unique_index(:oauth_tokens, [:token_hash])
    create index(:oauth_tokens, [:grant_id])
    create index(:oauth_tokens, [:family_id])
  end
end
