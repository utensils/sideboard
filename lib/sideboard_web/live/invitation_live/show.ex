defmodule SideboardWeb.InvitationLive.Show do
  use SideboardWeb, :live_view

  alias Sideboard.Orgs

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <div :if={@invitation} class="card bg-base-100 border border-base-300">
        <div class="card-body">
          <h1 class="card-title">Join {@invitation.org.name}</h1>
          <p class="text-base-content/70">
            You were invited as <span class="badge badge-ghost">{@invitation.role}</span>
          </p>
          <div class="card-actions justify-end">
            <.button id="accept-invitation" phx-click="accept" class="btn btn-primary">
              Accept invitation
            </.button>
          </div>
        </div>
      </div>
      <div :if={!@invitation} class="alert alert-warning">
        <.icon name="hero-exclamation-triangle" class="size-5" />
        This invitation is invalid or has expired.
      </div>
    </Layouts.app>
    """
  end

  @impl true
  def mount(%{"token" => token}, _session, socket) do
    invitation =
      case Orgs.get_invitation_by_token(token) do
        {:ok, invitation} -> invitation
        {:error, _} -> nil
      end

    {:ok, assign(socket, token: token, invitation: invitation)}
  end

  @impl true
  def handle_event("accept", _params, socket) do
    case Orgs.accept_invitation(socket.assigns.current_scope.user, socket.assigns.token) do
      {:ok, org} ->
        {:noreply,
         socket
         |> put_flash(:info, "Welcome to #{org.name}.")
         |> push_navigate(to: ~p"/o/#{org.slug}")}

      {:error, :email_mismatch} ->
        {:noreply,
         put_flash(socket, :error, "This invitation was sent to a different email address.")}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "This invitation is invalid or has expired.")}
    end
  end
end
