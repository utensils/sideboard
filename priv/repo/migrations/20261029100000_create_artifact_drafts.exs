defmodule Sideboard.Repo.Migrations.CreateArtifactDrafts do
  use Ecto.Migration

  def change do
    # The code editor's live preview. One unsaved draft per person per
    # artifact, overwritten as they type; never part of the history.
    create table(:artifact_drafts) do
      add :org_id, references(:organizations, on_delete: :delete_all), null: false
      add :artifact_id, references(:artifacts, on_delete: :delete_all), null: false
      add :user_id, references(:users, on_delete: :delete_all), null: false
      add :html, :text, null: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:artifact_drafts, [:artifact_id, :user_id])
    create index(:artifact_drafts, [:org_id])
  end
end
