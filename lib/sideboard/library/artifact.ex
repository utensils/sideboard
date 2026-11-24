defmodule Sideboard.Library.Artifact do
  @moduledoc """
  A self-contained HTML document. Its content lives in immutable
  `Sideboard.Library.Version` rows; the artifact points at the current one and
  keeps the title, description, folder and tags.
  """
  use Ecto.Schema
  import Ecto.Changeset

  alias Sideboard.Library.{Folder, Tag, Version}

  schema "artifacts" do
    field :title, :string
    field :slug, :string
    field :description, :string
    field :metadata_revision, :integer, default: 1
    field :current_version_number, :integer, default: 0
    # `:public_link` lets anyone holding `share_token` view the current
    # version, read-only, without signing in.
    field :visibility, Ecto.Enum, values: [:org, :public_link], default: :org
    field :share_token, :string, redact: true
    field :org_id, :id
    field :created_by_user_id, :id

    belongs_to :folder, Folder
    belongs_to :current_version, Version
    has_many :versions, Version
    many_to_many :tags, Tag, join_through: "artifact_tags", on_replace: :delete

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(artifact, attrs) do
    artifact
    |> cast(attrs, [:title, :description, :folder_id])
    |> update_change(:title, &String.trim/1)
    |> validate_required([:title])
    |> validate_length(:title, max: 200)
    |> validate_length(:description, max: 2000)
    |> foreign_key_constraint(:folder_id)
  end

  @doc false
  def create_changeset(artifact, attrs) do
    artifact
    |> changeset(attrs)
    |> put_slug()
    |> unique_constraint([:org_id, :slug], error_key: :slug)
  end

  defp put_slug(changeset) do
    case get_field(changeset, :title) do
      title when is_binary(title) -> put_change(changeset, :slug, Sideboard.Slug.generate(title))
      _ -> changeset
    end
  end
end
