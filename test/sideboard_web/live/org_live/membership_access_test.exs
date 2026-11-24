defmodule SideboardWeb.MembershipAccessTest do
  use SideboardWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Sideboard.OrgsFixtures

  alias Sideboard.Orgs
  alias Sideboard.Orgs.Membership
  alias Sideboard.Repo

  setup %{conn: conn} do
    owner = org_scope_fixture()
    admin = member_scope_fixture(owner.org, :admin)
    membership = Repo.get_by!(Membership, org_id: owner.org.id, user_id: admin.user.id)
    members_path = ~p"/o/#{owner.org.slug}/settings/members"
    {:ok, owner_tab, _} = conn |> log_in_user(owner.user) |> live(members_path)
    {:ok, admin_tab, _} = conn |> log_in_user(admin.user) |> live(members_path)

    %{owner: owner, owner_tab: owner_tab, admin_tab: admin_tab, membership: membership}
  end

  test "demoting an admin invalidates their already connected page", assigns do
    %{owner_tab: owner_tab, admin_tab: admin_tab, membership: membership, owner: owner} = assigns
    owner_tab |> form("#role-form-#{membership.id}", %{role: "viewer"}) |> render_change()
    assert_redirect(admin_tab, ~p"/o/#{owner.org.slug}")
  end

  test "removing a member redirects their already connected page", assigns do
    %{owner_tab: owner_tab, admin_tab: admin_tab, membership: membership} = assigns

    owner_tab
    |> element("#member-#{membership.id} button[phx-click=remove_member]")
    |> render_click()

    assert_redirect(admin_tab, ~p"/")
  end

  test "an incoming admin write rechecks membership before the notification arrives", assigns do
    %{admin_tab: tab, membership: membership, owner: owner} = assigns
    membership |> Membership.changeset(%{role: :viewer}) |> Repo.update!()

    assert {:error, {:redirect, %{to: to}}} =
             tab
             |> form("#invite-form", invitation: %{email: "new@example.com", role: "editor"})
             |> render_submit()

    assert to == ~p"/o/#{owner.org.slug}"
    assert Orgs.list_pending_invitations(owner) == []
  end
end
