defmodule Sideboard.Repo.Migrations.IsolateAndRecoverArtifactDrafts do
  use Ecto.Migration

  def change do
    alter table(:artifact_drafts) do
      # Existing drafts predate base tracking. Recovery compares them to the latest document.
      add :base_version, :integer
      add :comparing, :boolean, null: false, default: false
      add :session_key, :uuid, null: false, default: "00000000-0000-0000-0000-000000000000"
    end

    create unique_index(:artifact_drafts, [:artifact_id, :user_id, :session_key])
    drop unique_index(:artifact_drafts, [:artifact_id, :user_id])
  end
end
