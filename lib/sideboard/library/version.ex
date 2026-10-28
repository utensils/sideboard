defmodule Sideboard.Library.Version do
  @moduledoc """
  One immutable snapshot of an artifact's HTML. Versions are only ever
  inserted; there is no `updated_at` and no update path.
  """
  use Ecto.Schema
  import Ecto.Changeset

  alias Sideboard.Library.HTML

  @sources [:mcp, :web_text, :web_code, :restore]

  # Large enough for inlined charts and images, small enough to keep rows sane.
  @max_html_bytes 5_000_000

  schema "artifact_versions" do
    field :number, :integer
    field :html, :string
    field :text_content, :string, default: ""
    field :change_summary, :string
    field :source, Ecto.Enum, values: @sources
    field :restored_from_number, :integer
    field :org_id, :id

    belongs_to :artifact, Sideboard.Library.Artifact
    belongs_to :author_user, Sideboard.Accounts.User
    belongs_to :author_agent, Sideboard.Agents.Agent

    timestamps(type: :utc_datetime, updated_at: false)
  end

  def sources, do: @sources
  def max_html_bytes, do: @max_html_bytes

  @doc false
  def changeset(version, attrs) do
    version
    |> cast(attrs, [:html, :change_summary, :source, :restored_from_number])
    |> validate_required([:html, :source])
    |> validate_length(:html, max: @max_html_bytes, count: :bytes)
    |> validate_length(:change_summary, max: 255)
    |> put_text_content()
    |> unique_constraint([:artifact_id, :number], error_key: :number)
  end

  defp put_text_content(%{valid?: true} = changeset) do
    html = get_field(changeset, :html)
    put_change(changeset, :text_content, HTML.text_content(html))
  end

  defp put_text_content(changeset), do: changeset
end
