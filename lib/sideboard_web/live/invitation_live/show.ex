defmodule SideboardWeb.InvitationLive.Show do
  use SideboardWeb, :live_view

  alias Sideboard.Orgs

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <div :if={@invitation} class="sb-card rounded-3xl p-8 text-center space-y-4">
        <span class="mx-auto grid place-items-center size-14 rounded-2xl bg-[#0ea5a4] text-white font-display text-2xl font-bold">
          {@invitation.org.name |> String.first() |> String.upcase()}
        </span>
        <h1 class="font-display text-3xl font-bold tracking-tight">
          Join {@invitation.org.name}
        </h1>
        <p class="text-base-content/65">
          You were invited as
          <span class="rounded-full bg-primary/10 text-primary px-2 py-0.5 text-sm font-semibold">
            {@invitation.role}
          </span>
        </p>
        <.button id="accept-invitation" phx-click="accept" class="btn btn-primary">
          Accept invitation
        </.button>
      </div>
      <div :if={!@invitation} class="sb-card p-8 text-center space-y-2">
        <.icon name="hero-exclamation-triangle" class="size-8 text-warning" />
        <p class="font-semibold">This invitation is invalid or has expired.</p>
        <p class="text-sm text-base-content/65">Ask a workspace admin to send a new one.</p>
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
