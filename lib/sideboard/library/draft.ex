defmodule Sideboard.Library.Draft do
  @moduledoc """
  Someone's unsaved HTML for an artifact, kept only so the usercontent origin
  can serve the code editor's live preview. Saving goes through versions;
  drafts are overwritten freely and never become history.
  """
  use Ecto.Schema
  import Ecto.Changeset

  schema "artifact_drafts" do
    field :html, :string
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
