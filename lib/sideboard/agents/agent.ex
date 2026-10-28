defmodule Sideboard.Agents.Agent do
  @moduledoc """
  An agent acting for a user in one organization: an MCP OAuth client or a
  personal API token. Versions and comments it writes point back here, so the
  UI can say "Claude (Sean's)".
  """
  use Ecto.Schema

  schema "agents" do
    field :name, :string
    field :kind, Ecto.Enum, values: [:api_token, :oauth_client]
    field :last_seen_at, :utc_datetime
    field :org_id, :id

    belongs_to :user, Sideboard.Accounts.User
    belongs_to :oauth_client, Sideboard.OAuth.Client

    timestamps(type: :utc_datetime)
  end
end
