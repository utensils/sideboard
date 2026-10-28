defmodule Sideboard.Repo.Migrations.CreateComments do
  use Ecto.Migration

  def change do
    create table(:comments) do
      add :org_id, references(:organizations, on_delete: :delete_all), null: false
      add :artifact_id, references(:artifacts, on_delete: :delete_all), null: false
      add :parent_id, references(:comments, on_delete: :delete_all)
      add :body, :text, null: false
      add :anchor_selector, :string
      add :anchor_quote, :text
      add :anchor_version_number, :integer
      add :status, :string, null: false, default: "open"
      add :author_user_id, references(:users, on_delete: :nilify_all)
      add :author_agent_id, references(:agents, on_delete: :nilify_all)
      add :resolved_by_user_id, references(:users, on_delete: :nilify_all)
      add :resolved_by_agent_id, references(:agents, on_delete: :nilify_all)
      add :resolved_at, :utc_datetime

      timestamps(type: :utc_datetime)
    end

    create index(:comments, [:artifact_id, :status])
    create index(:comments, [:parent_id])
    create index(:comments, [:org_id])
  end
end
