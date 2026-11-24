defmodule SideboardWeb.OrgHooks do
  @moduledoc """
  LiveView `on_mount` hooks that resolve the organization from the
  `:org_slug` URL parameter and put it, with the member's role, on
  `current_scope`.
  """
  use SideboardWeb, :verified_routes

  import Phoenix.Component, only: [assign: 3]
  import Phoenix.LiveView, only: [attach_hook: 4, connected?: 1, put_flash: 3, redirect: 2]

  alias Sideboard.Accounts
  alias Sideboard.Accounts.Scope
  alias Sideboard.Orgs

  def on_mount(:assign_org, %{"org_slug" => slug}, _session, socket) do
    %Scope{user: user} = scope = socket.assigns.current_scope

    # Subscribe first so a change made during mount is observed.
    if connected?(socket), do: Orgs.subscribe_memberships(user)

    case Orgs.get_user_org_by_slug(user, slug) do
      {org, role} ->
        user = Accounts.remember_last_org(user, org.id)
        scope = Scope.put_org(%{scope | user: user}, org, role)

        {:cont,
         socket
         |> assign(:current_scope, scope)
         |> assign(:user_orgs, Orgs.list_user_orgs(user))
         |> attach_hook(:workspace_membership, :handle_event, &check_event/3)
         |> attach_hook(:workspace_membership, :handle_info, &membership_changed/2)}

      nil ->
        {:halt,
         socket
         |> put_flash(:error, "That workspace doesn't exist or you're not a member.")
         |> redirect(to: ~p"/")}
    end
  end

  def on_mount(:require_admin, _params, _session, socket) do
    if Sideboard.Policy.can?(socket.assigns.current_scope, :manage_members) do
      {:cont, socket}
    else
      {:halt,
       socket
       |> put_flash(:error, "Only admins can manage this workspace.")
       |> redirect(to: ~p"/o/#{socket.assigns.current_scope.org.slug}")}
    end
  end

  defp membership_changed(
         {:membership_changed, org_id},
         %{assigns: %{current_scope: %{org: %{id: org_id}}}} = socket
       ) do
    check_membership(socket, :halt)
  end

  defp membership_changed({:membership_changed, _org_id}, socket), do: {:halt, socket}
  defp membership_changed(_message, socket), do: {:cont, socket}

  # A client event may be queued ahead of the PubSub message. Recheck the
  # membership before invoking handlers which consume mount-time permissions.
  defp check_event(_event, _params, socket), do: check_membership(socket, :cont)

  defp check_membership(socket, unchanged) do
    scope = socket.assigns.current_scope

    case Orgs.membership_role(scope) do
      nil ->
        {:halt,
         socket
         |> put_flash(:error, "You no longer have access to that workspace.")
         |> redirect(to: ~p"/")}

      role when role != scope.role ->
        {:halt,
         socket
         |> put_flash(:info, "Your workspace role has changed.")
         |> redirect(to: ~p"/o/#{scope.org.slug}")}

      _role ->
        {unchanged, socket}
    end
  end
end
