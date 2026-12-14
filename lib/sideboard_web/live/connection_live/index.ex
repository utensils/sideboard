defmodule SideboardWeb.ConnectionLive.Index do
  use SideboardWeb, :live_view

  import SideboardWeb.ArtifactComponents, only: [time_ago: 1]
  import SideboardWeb.McpSetupComponents, only: [mcp_setup: 1]

  alias Sideboard.OAuth
  alias Sideboard.OAuth.Client
  alias SideboardWeb.McpSetupComponents

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app
      flash={@flash}
      current_scope={@current_scope}
      user_orgs={@user_orgs}
      active={:agents}
    >
      <.header>
        Connected agents
        <:subtitle>
          Apps you've allowed to use Sideboard as you, in {@current_scope.org.name}. Disconnecting one signs it out everywhere at once.
        </:subtitle>
      </.header>

      <div class="sb-card p-6 space-y-3 ring-4 ring-primary/10 border-primary/40">
        <div class="flex items-center gap-3">
          <.avatar name="Agent" kind={:agent} size="lg" />
          <div>
            <h2 class="font-display text-lg font-semibold">Connect an agent</h2>
            <p class="text-sm text-base-content/65">
              Add Sideboard as an MCP server. It signs in as you, and you approve what it can do.
            </p>
          </div>
        </div>
        <.mcp_setup id="connect-agent" mcp_url={@mcp_url} client={@mcp_client} />
        <p class="text-sm text-base-content/65">
          Other clients: add a remote MCP server with the URL <code class="font-mono text-base-content">{@mcp_url}</code>.
          Prefer a token? <.link
            navigate={~p"/o/#{@current_scope.org.slug}/tokens"}
            class="link link-primary"
          >
            Create an API token
          </.link>.
        </p>
      </div>

      <div class="sb-card">
        <div class="p-6">
          <h2 class="font-display text-lg font-semibold mb-1">Connected</h2>
          <p :if={@grants == []} class="text-base-content/65 text-sm" id="no-grants">
            No apps are connected to this workspace yet. When an MCP client connects, it will ask
            for your permission and then appear here.
          </p>
          <ul :if={@grants != []} class="divide-y divide-base-300" id="grants">
            <li :for={grant <- @grants} id={"grant-#{grant.id}"} class="py-3 flex items-center gap-4">
              <.avatar name={grant.client.client_name} kind={:agent} />
              <div class="flex-1 min-w-0">
                <p class="font-semibold truncate">{grant.client.client_name}</p>
                <p class="text-xs text-base-content/60">
                  <span :if={host = Client.verified_host(grant.client)} class="font-mono">{host}</span>
                  <span :if={!Client.verified_host(grant.client)}>self-registered</span>
                  · {Enum.join(grant.scopes, ", ")} · connected {time_ago(grant.inserted_at)} · {if grant.last_used_at,
                    do: "used #{time_ago(grant.last_used_at)}",
                    else: "never used"}
                </p>
              </div>
              <button
                class="btn btn-sm btn-ghost text-error"
                phx-click="revoke"
                phx-value-id={grant.id}
                data-confirm={"Disconnect #{grant.client.client_name}? It will lose access immediately."}
              >
                Disconnect
              </button>
            </li>
          </ul>
        </div>
      </div>
    </Layouts.app>
    """
  end

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(
       page_title: "Connected agents",
       mcp_url: SideboardMCP.resource_url(),
       mcp_client: :claude
     )
     |> assign_grants()}
  end

  @impl true
  def handle_event("select_mcp_client", %{"client" => client}, socket) do
    {:noreply, assign(socket, :mcp_client, McpSetupComponents.parse_client(client))}
  end

  def handle_event("revoke", %{"id" => id}, socket) do
    case OAuth.revoke_grant(socket.assigns.current_scope, id) do
      {:ok, _grant} ->
        {:noreply, socket |> put_flash(:info, "Disconnected.") |> assign_grants()}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "That connection doesn't exist.")}
    end
  end

  defp assign_grants(socket) do
    assign(socket, :grants, OAuth.list_grants(socket.assigns.current_scope))
  end
end
