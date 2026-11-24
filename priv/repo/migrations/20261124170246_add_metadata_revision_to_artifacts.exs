defmodule Sideboard.Repo.Migrations.AddMetadataRevisionToArtifacts do
  use Ecto.Migration

  def change do
    alter table(:artifacts) do
      add :metadata_revision, :bigint, null: false, default: 1
    end
  end
end
