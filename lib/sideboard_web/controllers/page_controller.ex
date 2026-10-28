defmodule SideboardWeb.PageController do
  use SideboardWeb, :controller

  alias Sideboard.Accounts.Scope
  alias Sideboard.Orgs

  def home(%{assigns: %{current_scope: %Scope{user: user}}} = conn, _params) when user != nil do
    case landing_org(user) do
      {org, _role} -> redirect(conn, to: ~p"/o/#{org.slug}")
      nil -> redirect(conn, to: ~p"/orgs/new")
    end
  end

  def home(conn, _params), do: render(conn, :home)

  defp landing_org(user) do
    (user.last_org_id && Orgs.get_user_org(user, user.last_org_id)) || Orgs.default_user_org(user)
  end
end
