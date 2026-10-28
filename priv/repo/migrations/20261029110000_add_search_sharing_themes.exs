defmodule Sideboard.Repo.Migrations.AddSearchSharingThemes do
  use Ecto.Migration

  def up do
    alter table(:artifacts) do
      add :search_vector, :tsvector
      add :visibility, :string, null: false, default: "org"
      add :share_token, :string
    end

    create index(:artifacts, [:search_vector], using: :gin)
    create unique_index(:artifacts, [:share_token])

    # Title (A), description (B) and the current version's visible text (C),
    # each with English stems for recall and as plain words so stopwords and
    # exact terms ("may", product names) still match. Text is capped well
    # under tsvector's 1 MB limit.
    execute """
    CREATE FUNCTION artifacts_search_vector() RETURNS trigger LANGUAGE plpgsql AS $$
    DECLARE
      body text;
    BEGIN
      SELECT left(v.text_content, 200000) INTO body
        FROM artifact_versions v WHERE v.id = NEW.current_version_id;

      NEW.search_vector :=
        setweight(to_tsvector('english', coalesce(NEW.title, '')), 'A') ||
        setweight(to_tsvector('simple', coalesce(NEW.title, '')), 'A') ||
        setweight(to_tsvector('english', coalesce(NEW.description, '')), 'B') ||
        setweight(to_tsvector('simple', coalesce(NEW.description, '')), 'B') ||
        setweight(to_tsvector('english', coalesce(body, '')), 'C') ||
        setweight(to_tsvector('simple', coalesce(body, '')), 'C');
      RETURN NEW;
    END
    $$
    """

    execute """
    CREATE TRIGGER artifacts_search_vector
      BEFORE INSERT OR UPDATE OF title, description, current_version_id ON artifacts
      FOR EACH ROW EXECUTE FUNCTION artifacts_search_vector()
    """

    execute "UPDATE artifacts SET title = title"

    create table(:themes) do
      add :org_id, references(:organizations, on_delete: :delete_all), null: false
      add :shared, :map, null: false, default: %{}
      add :light, :map, null: false, default: %{}
      add :dark, :map, null: false, default: %{}

      timestamps(type: :utc_datetime)
    end

    create unique_index(:themes, [:org_id])
  end

  def down do
    drop table(:themes)
    execute "DROP TRIGGER artifacts_search_vector ON artifacts"
    execute "DROP FUNCTION artifacts_search_vector()"

    alter table(:artifacts) do
      remove :search_vector
      remove :visibility
      remove :share_token
    end
  end
end
