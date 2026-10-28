defmodule Sideboard.Agents.ApiToken do
  @moduledoc """
  A personal API token for one organization. Only a SHA-256 hash of the token
  is stored; the raw value is shown once, when it is created.
  """
  use Ecto.Schema
  import Ecto.Changeset

  alias Sideboard.Policy

  @prefix "sb_pat_"

  schema "api_tokens" do
    field :name, :string
    field :token_hash, :binary, redact: true
    field :token_prefix, :string
    field :scopes, {:array, :string}, default: []
    field :last_used_at, :utc_datetime
    field :expires_at, :utc_datetime
    field :revoked_at, :utc_datetime
    field :org_id, :id
    field :user_id, :id

    belongs_to :agent, Sideboard.Agents.Agent

    timestamps(type: :utc_datetime)
  end

  def prefix, do: @prefix

  @doc """
  Generates a raw token and its hash.
  """
  def generate do
    raw = @prefix <> Base.url_encode64(:crypto.strong_rand_bytes(32), padding: false)
    {raw, hash(raw)}
  end

  def hash(raw), do: :crypto.hash(:sha256, raw)

  @doc false
  def changeset(token, attrs) do
    token
    |> cast(attrs, [:name, :scopes, :expires_at])
    |> update_change(:name, &String.trim/1)
    |> validate_required([:name])
    |> validate_length(:name, max: 60)
    |> validate_subset(:scopes, Policy.oauth_scopes())
    |> validate_some_scope()
  end

  defp validate_some_scope(changeset) do
    if get_field(changeset, :scopes) in [nil, []],
      do: add_error(changeset, :scopes, "pick at least one scope"),
      else: changeset
  end
end
