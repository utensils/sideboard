defmodule Sideboard.OAuth.Client do
  @moduledoc """
  An OAuth client. CIMD clients (`kind: :cimd`) are identified by the HTTPS URL
  of their metadata document, which is fetched and cached here; DCR clients
  (`kind: :dcr`, deprecated) registered themselves at `/oauth/register`.

  Every client is public: no secrets are issued or accepted.
  """
  use Ecto.Schema

  schema "oauth_clients" do
    field :client_id, :string
    field :kind, Ecto.Enum, values: [:cimd, :dcr]
    field :client_name, :string
    field :client_uri, :string
    field :redirect_uris, {:array, :string}, default: []
    field :metadata, :map, default: %{}
    field :fetched_at, :utc_datetime
    field :expires_at, :utc_datetime

    timestamps(type: :utc_datetime)
  end

  @doc """
  The host the user should check on the consent screen: the metadata
  document's host for CIMD clients, nil for self-registered ones.
  """
  def verified_host(%__MODULE__{kind: :cimd, client_id: client_id}), do: URI.parse(client_id).host
  def verified_host(%__MODULE__{}), do: nil
end
