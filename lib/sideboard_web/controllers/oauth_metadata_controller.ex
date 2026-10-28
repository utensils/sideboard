defmodule SideboardWeb.OAuthMetadataController do
  @moduledoc """
  Discovery documents: OAuth 2.0 Protected Resource Metadata for the MCP
  server (RFC 9728) and Authorization Server Metadata (RFC 8414).
  """
  use SideboardWeb, :controller

  alias Sideboard.{OAuth, Policy}

  def protected_resource(conn, _params) do
    json(conn, %{
      resource: OAuth.canonical_resource(),
      resource_name: "Sideboard",
      authorization_servers: [OAuth.issuer()],
      scopes_supported: Policy.oauth_scopes(),
      bearer_methods_supported: ["header"]
    })
  end

  def authorization_server(conn, _params) do
    issuer = OAuth.issuer()

    json(conn, %{
      issuer: issuer,
      authorization_endpoint: issuer <> ~p"/oauth/authorize",
      token_endpoint: issuer <> ~p"/oauth/token",
      registration_endpoint: issuer <> ~p"/oauth/register",
      revocation_endpoint: issuer <> ~p"/oauth/revoke",
      scopes_supported: Policy.oauth_scopes(),
      response_types_supported: ["code"],
      response_modes_supported: ["query"],
      grant_types_supported: ["authorization_code", "refresh_token"],
      code_challenge_methods_supported: ["S256"],
      token_endpoint_auth_methods_supported: ["none"],
      revocation_endpoint_auth_methods_supported: ["none"],
      client_id_metadata_document_supported: true,
      authorization_response_iss_parameter_supported: true
    })
  end
end
