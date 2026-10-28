defmodule SideboardMCP.TestClient do
  @moduledoc """
  Talks to `/mcp` from ConnTests the way an MCP client would.

  `call/4` uses the stateless 2026-07-28 binding (headers mirrored from the
  body). Legacy-era responses arrive SSE-framed; `decode/1` reads both.

  Tool handlers run in processes the anubis supervisor starts, outside the
  test's `$callers`, so tests using this must not be `async` (the SQL sandbox
  then runs in shared mode).
  """

  import Plug.Conn
  import Phoenix.ConnTest

  @endpoint SideboardWeb.Endpoint
  @version "2026-07-28"

  def meta do
    %{
      "io.modelcontextprotocol/protocolVersion" => @version,
      "io.modelcontextprotocol/clientInfo" => %{"name" => "test-agent", "version" => "1.0"},
      "io.modelcontextprotocol/clientCapabilities" => %{}
    }
  end

  @doc """
  Sends one JSON-RPC request and returns the conn.
  """
  def request(token, method, params, name \\ nil) do
    headers =
      [
        {"accept", "application/json, text/event-stream"},
        {"content-type", "application/json"},
        {"mcp-protocol-version", @version},
        {"mcp-method", method}
      ] ++ if(name, do: [{"mcp-name", name}], else: []) ++ auth(token)

    body = %{
      "jsonrpc" => "2.0",
      "id" => System.unique_integer([:positive]),
      "method" => method,
      "params" => Map.put(params, "_meta", meta())
    }

    headers
    |> Enum.reduce(build_conn(), fn {k, v}, conn -> put_req_header(conn, k, v) end)
    |> post("/mcp", Jason.encode!(body))
  end

  @doc """
  Calls a tool and returns `{:ok, structured}` or `{:error, structured}` for
  tool-level errors. Protocol errors come back as `{:rpc_error, error}`.
  """
  def call(token, tool, args \\ %{}) do
    conn = request(token, "tools/call", %{"name" => tool, "arguments" => args}, tool)

    case decode(conn.resp_body) do
      %{"result" => %{"isError" => true, "structuredContent" => data}} -> {:error, data}
      %{"result" => %{"structuredContent" => data}} -> {:ok, data}
      %{"result" => result} -> {:ok, result}
      %{"error" => error} -> {:rpc_error, error}
    end
  end

  def decode("event: " <> _ = sse) do
    sse
    |> String.split("\n")
    |> Enum.find_value(fn
      "data: " <> json -> Jason.decode!(json)
      _ -> nil
    end)
  end

  def decode(json), do: Jason.decode!(json)

  defp auth(nil), do: []
  defp auth(token), do: [{"authorization", "Bearer " <> token}]
end
