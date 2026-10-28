defmodule Sideboard.OAuth.Token do
  @moduledoc """
  An access token (`sb_at_…`, one hour) or refresh token (`sb_rt_…`, 30 days)
  issued under a grant. Only SHA-256 hashes are stored.

  Tokens issued from one authorization code share a `family_id`. Refresh
  tokens rotate on every use, and presenting one that was already used revokes
  its whole family.
  """
  use Ecto.Schema

  schema "oauth_tokens" do
    field :kind, Ecto.Enum, values: [:access, :refresh]
    field :token_hash, :binary, redact: true
    field :family_id, :binary_id
    field :scopes, {:array, :string}, default: []
    field :resource, :string
    field :expires_at, :utc_datetime
    field :used_at, :utc_datetime
    field :revoked_at, :utc_datetime

    belongs_to :grant, Sideboard.OAuth.Grant

    timestamps(type: :utc_datetime, updated_at: false)
  end

  @prefixes %{access: "sb_at_", refresh: "sb_rt_"}

  def prefix(kind), do: Map.fetch!(@prefixes, kind)

  @doc """
  Generates a raw token of `kind` and its hash.
  """
  def generate(kind) do
    raw = prefix(kind) <> Base.url_encode64(:crypto.strong_rand_bytes(32), padding: false)
    {raw, hash(raw)}
  end

  def hash(raw), do: :crypto.hash(:sha256, raw)
end
