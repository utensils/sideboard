defmodule Sideboard.Repo.Migrations.CreateLibrary do
  use Ecto.Migration

  def change do
    create table(:folders) do
      add :org_id, references(:organizations, on_delete: :delete_all), null: false
      add :parent_id, references(:folders, on_delete: :delete_all)
      add :name, :citext, null: false
      add :position, :integer, null: false, default: 0

      timestamps(type: :utc_datetime)
    end

    # Root folders have a NULL parent; treat NULLs as equal so two root folders
    # can't share a name.
    create unique_index(:folders, [:org_id, :parent_id, :name], nulls_distinct: false)
    create index(:folders, [:parent_id])

    create table(:tags) do
      add :org_id, references(:organizations, on_delete: :delete_all), null: false
      add :name, :citext, null: false
      add :color, :string

      timestamps(type: :utc_datetime)
    end

    create unique_index(:tags, [:org_id, :name])

    create table(:artifacts) do
      add :org_id, references(:organizations, on_delete: :delete_all), null: false
      add :folder_id, references(:folders, on_delete: :nilify_all)
      add :created_by_user_id, references(:users, on_delete: :nilify_all)
      add :title, :string, null: false
      add :slug, :string, null: false
      add :description, :text
      add :current_version_number, :integer, null: false, default: 0

      timestamps(type: :utc_datetime)
    end

    create unique_index(:artifacts, [:org_id, :slug])
    create index(:artifacts, [:org_id, :updated_at])
    create index(:artifacts, [:folder_id])

    create table(:artifact_versions) do
      add :org_id, references(:organizations, on_delete: :delete_all), null: false
      add :artifact_id, references(:artifacts, on_delete: :delete_all), null: false
      add :author_user_id, references(:users, on_delete: :nilify_all)
      add :number, :integer, null: false
      add :html, :text, null: false
      add :text_content, :text, null: false, default: ""
      add :change_summary, :string
      add :source, :string, null: false
      add :restored_from_number, :integer

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create unique_index(:artifact_versions, [:artifact_id, :number])
    create index(:artifact_versions, [:org_id])

    alter table(:artifacts) do
      add :current_version_id, references(:artifact_versions, on_delete: :nilify_all)
    end

    create table(:artifact_tags, primary_key: false) do
      add :artifact_id, references(:artifacts, on_delete: :delete_all),
        null: false,
        primary_key: true

      add :tag_id, references(:tags, on_delete: :delete_all), null: false, primary_key: true
    end

    create index(:artifact_tags, [:tag_id])
  end
end
