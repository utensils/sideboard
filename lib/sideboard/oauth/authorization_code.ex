defmodule Sideboard.OAuth.AuthorizationCode do
  @moduledoc """
  A one-time authorization code, valid for 60 seconds. Only its hash is
  stored.
  """
  use Ecto.Schema

  schema "oauth_authorization_codes" do
    field :code_hash, :binary, redact: true
    field :redirect_uri, :string
    field :code_challenge, :string
    field :scopes, {:array, :string}, default: []
    field :resource, :string
    field :expires_at, :utc_datetime
    field :used_at, :utc_datetime
    field :family_id, :binary_id
    field :org_id, :id
    field :user_id, :id

    belongs_to :client, Sideboard.OAuth.Client

    timestamps(type: :utc_datetime, updated_at: false)
  end
end
