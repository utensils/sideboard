defmodule SideboardWeb.Plugs.McpBearerAuth do
  @moduledoc """
  Authenticates `/mcp` requests with a bearer token and assigns
  `current_scope`, which reaches tool handlers through `frame.assigns`.

  Accepts personal API tokens (`sb_pat_…`) and OAuth access tokens
  (`sb_at_…`) issued for this MCP server. Failures answer 401 with a
  `WWW-Authenticate` challenge pointing at the protected resource metadata, so
  MCP clients can discover how to sign in.
  """
  @behaviour Plug

  import Plug.Conn

  alias Sideboard.{Agents, OAuth, Policy}

  @impl true
  def init(opts), do: opts

  @impl true
  def call(conn, _opts) do
    case bearer_token(conn) do
      nil ->
        challenge(conn, nil)

      token ->
        case authenticate(token) do
          {:ok, scope} -> assign(conn, :current_scope, scope)
          {:error, _} -> challenge(conn, "invalid_token")
        end
    end
  end

  defp authenticate("sb_pat_" <> _ = token), do: Agents.authenticate_api_token(token)
  defp authenticate("sb_at_" <> _ = token), do: OAuth.authenticate_access_token(token)
  defp authenticate(_token), do: {:error, :invalid}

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
      [
        ~s(resource_metadata="#{SideboardMCP.resource_metadata_url()}"),
        ~s(scope="#{Enum.join(Policy.oauth_scopes(), " ")}")
      ] ++
        if(error, do: [~s(error="#{error}")], else: [])

    conn
    |> put_resp_header("www-authenticate", "Bearer " <> Enum.join(params, ", "))
    |> put_resp_content_type("application/json")
    |> send_resp(401, Jason.encode!(%{error: error || "missing_token"}))
    |> halt()
  end
end
