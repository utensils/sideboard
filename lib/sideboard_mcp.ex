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

  @doc """
  The `Sideboard.Policy` action the named tool needs, `nil` if any token may
  call it, or `:unknown` for a name that isn't a tool. Each tool declares its
  action in `required_action/0`, which it also authorizes with.
  """
  def tool_action(name) do
    case Enum.find(SideboardMCP.Server.__components__(:tool), &(&1.name == name)) do
      nil -> :unknown
      tool -> tool.handler.required_action()
    end
  end
end
