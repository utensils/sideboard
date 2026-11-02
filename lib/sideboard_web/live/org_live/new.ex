defmodule SideboardWeb.OrgLive.New do
  use SideboardWeb, :live_view

  alias Sideboard.Orgs
  alias Sideboard.Orgs.Organization

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <.header>
        New team workspace
        <:subtitle>A shared space for your team's artifacts, comments and agents.</:subtitle>
      </.header>

      <.form
        for={@form}
        id="org-form"
        phx-change="validate"
        phx-submit="save"
        class="sb-card p-6 sm:p-8 space-y-2"
      >
        <.input
          field={@form[:name]}
          label="Name"
          placeholder="Acme Research"
          required
          phx-mounted={JS.focus()}
        />
        <.input field={@form[:slug]} label="URL" placeholder="acme" />
        <div class="flex justify-end pt-2">
          <.button class="btn btn-primary" phx-disable-with="Creating...">Create workspace</.button>
        </div>
      </.form>
    </Layouts.app>
    """
  end

  @impl true
  def mount(_params, _session, socket) do
    {:ok, assign(socket, form: to_form(Organization.create_changeset(%Organization{}, %{})))}
  end

  @impl true
  def handle_event("validate", %{"organization" => params}, socket) do
    changeset =
      %Organization{}
      |> Organization.create_changeset(params)
      |> Map.put(:action, :validate)

    {:noreply, assign(socket, form: to_form(changeset))}
  end

  def handle_event("save", %{"organization" => params}, socket) do
    case Orgs.create_org(socket.assigns.current_scope.user, params) do
      {:ok, org} ->
        {:noreply,
         socket
         |> put_flash(:info, "Workspace created.")
         |> push_navigate(to: ~p"/o/#{org.slug}")}

      {:error, changeset} ->
        {:noreply, assign(socket, form: to_form(changeset))}
    end
  end
end
