defmodule SideboardMCP.Server do
  @moduledoc """
  The Sideboard MCP server, mounted at `/mcp` over Streamable HTTP. It serves
  both the stateless 2026-07-28 protocol and the earlier session-based ones.

  Authentication happens before requests reach it (see `SideboardMCP`), and
  every tool authorizes through `SideboardMCP.Reply.authorized/3`.
  """
  use Anubis.Server,
    name: "sideboard",
    version: "0.1.0",
    capabilities: [:tools]

  component(SideboardMCP.Tools.Whoami, name: "whoami")

  @impl true
  def init(client_info, frame), do: {:ok, assign(frame, :client_info, client_info)}
end
