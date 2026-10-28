defmodule SideboardWeb.Plugs.McpScopeCheck do
  @moduledoc """
  Answers a `tools/call` whose OAuth token lacks the tool's scope with HTTP 403
  and an `insufficient_scope` challenge naming the scope, so the client can
  step up its authorization (MCP spec, "Scope Challenge Handling").

  Personal API tokens can't step up, so they fall through and get the
  tool-level `insufficient_scope` error from `SideboardMCP.Reply` instead. So
  do role failures: re-authorizing can't fix those.
  """
  @behaviour Plug

  import Plug.Conn

  alias Sideboard.Accounts.Scope
  alias Sideboard.Agents.Agent
  alias Sideboard.Policy

  @impl true
  def init(opts), do: opts

  @impl true
  def call(
        %{
          assigns: %{current_scope: %Scope{agent: %Agent{kind: :oauth_client}} = scope},
          body_params: %{"method" => "tools/call", "params" => %{"name" => name}}
        } = conn,
        _opts
      )
      when is_binary(name) do
    with action when is_atom(action) and action not in [nil, :unknown] <-
           SideboardMCP.tool_action(name),
         {:error, :insufficient_scope} <- Policy.authorize(scope, action) do
      challenge(conn, Policy.required_scope(action))
    else
      _ -> conn
    end
  end

  def call(conn, _opts), do: conn

  defp challenge(conn, required) do
    header =
      Enum.join(
        [
          ~s(Bearer error="insufficient_scope"),
          ~s(scope="#{required}"),
          ~s(resource_metadata="#{SideboardMCP.resource_metadata_url()}"),
          ~s(error_description="This tool needs the #{required} scope")
        ],
        ", "
      )

    conn
    |> put_resp_header("www-authenticate", header)
    |> put_resp_content_type("application/json")
    |> send_resp(403, Jason.encode!(%{error: "insufficient_scope", scope: required}))
    |> halt()
  end
end
