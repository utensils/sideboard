defmodule SideboardWeb.Plugs.Cors do
  @moduledoc """
  Open CORS for the OAuth metadata and token endpoints, which browser-based
  MCP clients call cross-origin. Safe because these endpoints never read
  cookies: everything they need is in the request. Preflight requests are
  answered here.
  """
  @behaviour Plug

  import Plug.Conn

  @impl true
  def init(opts), do: opts

  @impl true
  def call(conn, _opts) do
    conn =
      conn
      |> put_resp_header("access-control-allow-origin", "*")
      |> put_resp_header("access-control-allow-methods", "GET, POST, OPTIONS")
      |> put_resp_header(
        "access-control-allow-headers",
        "authorization, content-type, mcp-protocol-version"
      )
      |> put_resp_header("access-control-max-age", "86400")

    if conn.method == "OPTIONS", do: conn |> send_resp(204, "") |> halt(), else: conn
  end
end
