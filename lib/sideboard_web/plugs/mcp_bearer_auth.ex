defmodule SideboardWeb.Plugs.McpBearerAuth do
  @moduledoc """
  Authenticates `/mcp` requests with a bearer token and assigns
  `current_scope`, which reaches tool handlers through `frame.assigns`.

  Failures answer 401 with a `WWW-Authenticate` challenge pointing at the
  protected resource metadata, so MCP clients can discover how to sign in.
  """
  @behaviour Plug

  import Plug.Conn

  alias Sideboard.Agents

  @impl true
  def init(opts), do: opts

  @impl true
  def call(conn, _opts) do
    case bearer_token(conn) do
      nil ->
        challenge(conn, nil)

      token ->
        case Agents.authenticate_api_token(token) do
          {:ok, scope} -> assign(conn, :current_scope, scope)
          {:error, _} -> challenge(conn, "invalid_token")
        end
    end
  end

  defp bearer_token(conn) do
    with [header] <- get_req_header(conn, "authorization"),
         [scheme, token] <- String.split(header, " ", parts: 2),
         "bearer" <- String.downcase(scheme),
         token when token != "" <- String.trim(token) do
      token
    else
      _ -> nil
    end
  end

  defp challenge(conn, error) do
    params =
      [~s(resource_metadata="#{SideboardMCP.resource_metadata_url()}")] ++
        if(error, do: [~s(error="#{error}")], else: [])

    conn
    |> put_resp_header("www-authenticate", "Bearer " <> Enum.join(params, ", "))
    |> put_resp_content_type("application/json")
    |> send_resp(401, Jason.encode!(%{error: error || "missing_token"}))
    |> halt()
  end
end
