defmodule SideboardWeb.Plugs.McpOriginCheck do
  @moduledoc """
  Rejects browser requests to `/mcp` from other origins, as the MCP transport
  spec requires, to stop DNS-rebinding and cross-site requests. Requests
  without an `Origin` header (agents, CLIs) pass.
  """
  @behaviour Plug

  import Plug.Conn

  @impl true
  def init(opts), do: opts

  @impl true
  def call(conn, _opts) do
    case get_req_header(conn, "origin") do
      [] ->
        conn

      [origin] ->
        if origin == SideboardWeb.Endpoint.url(), do: conn, else: forbidden(conn)

      _many ->
        forbidden(conn)
    end
  end

  defp forbidden(conn) do
    conn
    |> put_resp_content_type("application/json")
    |> send_resp(403, ~s({"error":"forbidden_origin"}))
    |> halt()
  end
end
