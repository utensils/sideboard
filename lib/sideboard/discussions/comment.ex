defmodule Sideboard.Discussions.Comment do
  @moduledoc """
  A comment on an artifact. Top-level comments start threads, can be anchored
  to a spot in the document (a CSS selector plus a short quote of the text,
  for re-anchoring after edits) and are `open` or `resolved`. Replies are one
  level deep and carry neither anchor nor status.
  """
  use Ecto.Schema
  import Ecto.Changeset

  alias Sideboard.Accounts.User
  alias Sideboard.Agents.Agent

  schema "comments" do
    field :body, :string
    field :anchor_selector, :string
    field :anchor_quote, :string
    field :anchor_version_number, :integer
    field :status, Ecto.Enum, values: [:open, :resolved], default: :open
    field :resolved_at, :utc_datetime
    field :org_id, :id
    field :artifact_id, :id

    belongs_to :parent, __MODULE__
    has_many :replies, __MODULE__, foreign_key: :parent_id
    belongs_to :author_user, User
    belongs_to :author_agent, Agent
    belongs_to :resolved_by_user, User
    belongs_to :resolved_by_agent, Agent

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(comment, attrs) do
    comment
    |> cast(attrs, [:body, :anchor_selector, :anchor_quote])
    |> update_change(:body, &String.trim/1)
    |> validate_required([:body])
    |> validate_length(:body, max: 10_000)
    |> validate_length(:anchor_selector, max: 255)
    |> validate_length(:anchor_quote, max: 500)
  end

  @doc false
  def reply_changeset(comment, attrs) do
    comment
    |> cast(attrs, [:body])
    |> update_change(:body, &String.trim/1)
    |> validate_required([:body])
    |> validate_length(:body, max: 10_000)
  end
end
