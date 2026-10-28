defmodule Sideboard.Repo.Migrations.CreateOrgs do
  use Ecto.Migration

  def change do
    alter table(:users) do
      add :name, :string
      add :avatar_url, :string
    end

    create table(:user_identities) do
      add :user_id, references(:users, on_delete: :delete_all), null: false
      add :provider, :string, null: false
      add :uid, :string, null: false
      add :email, :citext

      timestamps(type: :utc_datetime)
    end

    create unique_index(:user_identities, [:provider, :uid])
    create index(:user_identities, [:user_id])

    create table(:organizations) do
      add :name, :string, null: false
      add :slug, :citext, null: false
      add :personal, :boolean, null: false, default: false
      add :cdn_allowlist, {:array, :string}, null: false, default: []

      timestamps(type: :utc_datetime)
    end

    create unique_index(:organizations, [:slug])

    alter table(:users) do
      add :last_org_id, references(:organizations, on_delete: :nilify_all)
    end

    create table(:memberships) do
      add :org_id, references(:organizations, on_delete: :delete_all), null: false
      add :user_id, references(:users, on_delete: :delete_all), null: false
      add :role, :string, null: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:memberships, [:org_id, :user_id])
    create index(:memberships, [:user_id])

    create table(:invitations) do
      add :org_id, references(:organizations, on_delete: :delete_all), null: false
      add :invited_by_id, references(:users, on_delete: :nilify_all)
      add :email, :citext, null: false
      add :role, :string, null: false
      add :token_hash, :binary, null: false
      add :expires_at, :utc_datetime, null: false
      add :accepted_at, :utc_datetime

      timestamps(type: :utc_datetime)
    end

    create unique_index(:invitations, [:token_hash])
    create index(:invitations, [:org_id])
    create index(:invitations, [:email])
  end
end
