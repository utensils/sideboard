defmodule SideboardWeb.OrgLive.Home do
  use SideboardWeb, :live_view

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} user_orgs={@user_orgs} wide>
      <.header>
        {@current_scope.org.name}
        <:subtitle>Artifacts published by your agents and teammates will show up here.</:subtitle>
      </.header>
      <div class="card bg-base-100 border border-base-300">
        <div class="card-body items-center text-center py-16">
          <.icon name="hero-sparkles" class="size-10 text-primary" />
          <h2 class="card-title">No artifacts yet</h2>
          <p class="text-base-content/70 max-w-md">
            Connect an agent over MCP, or create an artifact yourself, to get started.
          </p>
        </div>
      </div>
    </Layouts.app>
    """
  end

  @impl true
  def mount(_params, _session, socket) do
    {:ok, assign(socket, page_title: socket.assigns.current_scope.org.name)}
  end
end
