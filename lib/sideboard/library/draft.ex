defmodule Sideboard.Library.Draft do
  @moduledoc """
  An editing session’s private, recoverable HTML preview and its published baseline.
  """
  use Ecto.Schema
  import Ecto.Changeset

  schema "artifact_drafts" do
    field :html, :string
    field :session_key, Ecto.UUID
    field :base_version, :integer
    field :comparing, :boolean, default: false
    field :org_id, :id
    field :artifact_id, :id
    field :user_id, :id

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(draft, attrs) do
    draft
    |> cast(attrs, [:html])
    |> validate_required([:html])
    |> validate_length(:html, max: Sideboard.Library.Version.max_html_bytes(), count: :bytes)
  end
end
