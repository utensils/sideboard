defmodule Sideboard.OAuth.Grant do
  @moduledoc """
  A user's authorization of one OAuth client in one organization: a row on the
  "Connected agents" page. Re-authorizing the same client updates the grant;
  revoking it revokes every token issued under it.
  """
  use Ecto.Schema

  schema "oauth_grants" do
    field :scopes, {:array, :string}, default: []
    field :last_used_at, :utc_datetime
    field :revoked_at, :utc_datetime
    field :org_id, :id

    belongs_to :user, Sideboard.Accounts.User
    belongs_to :client, Sideboard.OAuth.Client
    belongs_to :agent, Sideboard.Agents.Agent

    timestamps(type: :utc_datetime)
  end
end
