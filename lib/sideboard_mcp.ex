defmodule SideboardMCP do
  @moduledoc """
  The MCP surface of Sideboard: `SideboardMCP.Server` and its tools, behind
  `SideboardWeb.Plugs.McpOriginCheck` and `SideboardWeb.Plugs.McpBearerAuth`.
  """

  @doc """
  The canonical URI of the MCP resource; OAuth tokens are bound to it.
  """
  def resource_url, do: SideboardWeb.Endpoint.url() <> "/mcp"

  @doc """
  Where clients discover how to get a token (RFC 9728).
  """
  def resource_metadata_url,
    do: SideboardWeb.Endpoint.url() <> "/.well-known/oauth-protected-resource/mcp"
end
