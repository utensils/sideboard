defmodule SideboardWeb.ConnectionLive.Index do
  use SideboardWeb, :live_view

  import SideboardWeb.ArtifactComponents, only: [time_ago: 1]

  alias Sideboard.OAuth
  alias Sideboard.OAuth.Client

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} user_orgs={@user_orgs}>
      <.header>
        Connected agents
        <:subtitle>
          Apps you've allowed to use Sideboard as you, in {@current_scope.org.name}. Disconnecting one signs it out everywhere at once.
        </:subtitle>
      </.header>

      <div class="card bg-base-100 border border-base-300">
        <div class="card-body">
          <p :if={@grants == []} class="text-base-content/70 text-sm" id="no-grants">
            No apps are connected to this workspace. When an MCP client such as Claude Code
            connects to <span class="font-mono">{@mcp_url}</span>, it will ask for your permission
            and then appear here.
          </p>
          <ul :if={@grants != []} class="divide-y divide-base-300" id="grants">
            <li :for={grant <- @grants} id={"grant-#{grant.id}"} class="py-3 flex items-center gap-4">
              <div class="flex-1 min-w-0">
                <p class="font-medium truncate">{grant.client.client_name}</p>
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
     |> assign(page_title: "Connected agents", mcp_url: SideboardMCP.resource_url())
     |> assign_grants()}
  end

  @impl true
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
