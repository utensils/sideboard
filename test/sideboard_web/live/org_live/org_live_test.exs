defmodule SideboardWeb.OrgLiveTest do
  use SideboardWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Sideboard.AccountsFixtures
  import Sideboard.OrgsFixtures

  alias Sideboard.Orgs

  defp log_in(conn, scope), do: log_in_user(conn, scope.user)

  test "/ redirects to the user's last or personal workspace", %{conn: conn} do
    user = user_fixture()
    [{personal, :owner}] = Orgs.list_user_orgs(user)

    assert redirected_to(conn |> log_in_user(user) |> get(~p"/")) == ~p"/o/#{personal.slug}"

    other = org_fixture(user, %{name: "Acme", slug: "acme"})
    {:ok, _lv, _html} = conn |> log_in_user(user) |> live(~p"/o/#{other.slug}")
    assert redirected_to(conn |> log_in_user(user) |> get(~p"/")) == ~p"/o/acme"
  end

  test "members see the workspace with the org switcher", %{conn: conn} do
    scope = org_scope_fixture(:viewer)
    {:ok, lv, html} = conn |> log_in(scope) |> live(~p"/o/#{scope.org.slug}")
    assert html =~ scope.org.name
    assert has_element?(lv, "#org-switcher")
  end

  test "non-members are turned away", %{conn: conn} do
    scope = org_scope_fixture(:owner)
    outsider = user_fixture()

    assert {:error, {:redirect, %{to: "/", flash: %{"error" => error}}}} =
             conn |> log_in_user(outsider) |> live(~p"/o/#{scope.org.slug}")

    assert error =~ "not a member"
  end

  test "settings require admin", %{conn: conn} do
    scope = org_scope_fixture(:editor)

    assert {:error, {:redirect, %{to: to}}} =
             conn |> log_in(scope) |> live(~p"/o/#{scope.org.slug}/settings")

    assert to == ~p"/o/#{scope.org.slug}"
  end

  test "admins invite members and change roles", %{conn: conn} do
    admin = org_scope_fixture(:admin)
    editor = member_scope_fixture(admin.org, :editor)
    {:ok, lv, _html} = conn |> log_in(admin) |> live(~p"/o/#{admin.org.slug}/settings/members")

    lv
    |> form("#invite-form", invitation: %{email: "new@example.com", role: "viewer"})
    |> render_submit()

    assert render(lv) =~ "Invitation sent to new@example.com"
    assert has_element?(lv, "#invitations", "new@example.com")

    [m] = for m <- Orgs.list_members(admin), m.user_id == editor.user.id, do: m
    lv |> form("#role-form-#{m.id}", %{membership_id: m.id, role: "viewer"}) |> render_change()
    assert {_, :viewer} = Orgs.get_user_org(editor.user, admin.org.id)
  end

  test "creating a workspace", %{conn: conn} do
    user = user_fixture()
    {:ok, lv, _html} = conn |> log_in_user(user) |> live(~p"/orgs/new")

    assert {:error, {:live_redirect, %{to: "/o/team-x"}}} =
             lv
             |> form("#org-form", organization: %{name: "Team X", slug: "team-x"})
             |> render_submit()
  end

  test "accepting an invitation", %{conn: conn} do
    admin = org_scope_fixture(:admin)
    invitee = user_fixture()
    {:ok, _} = Orgs.invite(admin, %{email: invitee.email, role: :editor}, & &1)
    assert_received {:email, %{subject: "You're invited" <> _, text_body: body}}
    token = body |> String.split() |> List.last()

    {:ok, lv, html} = conn |> log_in_user(invitee) |> live(~p"/invitations/#{token}")
    assert html =~ "Join #{admin.org.name}"

    assert {:error, {:live_redirect, %{to: to}}} =
             lv |> element("#accept-invitation") |> render_click()

    assert to == ~p"/o/#{admin.org.slug}"
  end
end
