defmodule SideboardWeb.OrgHooks do
  @moduledoc """
  LiveView `on_mount` hooks that resolve the organization from the
  `:org_slug` URL parameter and put it, with the member's role, on
  `current_scope`.
  """
  use SideboardWeb, :verified_routes

  import Phoenix.Component, only: [assign: 3]
  import Phoenix.LiveView, only: [put_flash: 3, redirect: 2]

  alias Sideboard.Accounts
  alias Sideboard.Accounts.Scope
  alias Sideboard.Orgs

  def on_mount(:assign_org, %{"org_slug" => slug}, _session, socket) do
    %Scope{user: user} = scope = socket.assigns.current_scope

    case Orgs.get_user_org_by_slug(user, slug) do
      {org, role} ->
        user = Accounts.remember_last_org(user, org.id)
        scope = Scope.put_org(%{scope | user: user}, org, role)

        {:cont,
         socket
         |> assign(:current_scope, scope)
         |> assign(:user_orgs, Orgs.list_user_orgs(user))}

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
end
