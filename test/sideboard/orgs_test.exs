defmodule Sideboard.OrgsTest do
  use Sideboard.DataCase, async: true

  import Sideboard.AccountsFixtures
  import Sideboard.OrgsFixtures
  import Sideboard.Tenancy

  alias Sideboard.Accounts
  alias Sideboard.Orgs

  describe "registration" do
    test "creates a personal workspace owned by the new user" do
      {:ok, user} = Accounts.register_user(%{email: "ada@example.com"})

      assert [{org, :owner}] = Orgs.list_user_orgs(user)
      assert org.personal
      assert org.name == "ada's workspace"
      assert org.slug =~ ~r/^ada-[a-z0-9]+$/
    end

    test "rolls back the user if the workspace cannot be created" do
      assert {:error, %Ecto.Changeset{}} = Accounts.register_user(%{email: "not an email"})
      assert Repo.aggregate(Sideboard.Orgs.Organization, :count) == 0
    end
  end

  describe "create_org/2" do
    test "makes the creator owner and validates the slug" do
      user = user_fixture()
      assert {:ok, org} = Orgs.create_org(user, %{name: "Acme", slug: "acme"})
      assert {^org, :owner} = Orgs.get_user_org_by_slug(user, "acme")

      assert {:error, changeset} = Orgs.create_org(user, %{name: "Other", slug: "acme"})
      assert "has already been taken" in errors_on(changeset).slug

      assert {:error, changeset} = Orgs.create_org(user, %{name: "Bad", slug: "Not Valid"})
      assert errors_on(changeset).slug != []
    end
  end

  describe "memberships" do
    setup do
      owner = org_scope_fixture(:owner)
      %{owner: owner, org: owner.org}
    end

    test "admins change roles but cannot touch owners", %{owner: owner, org: org} do
      admin = member_scope_fixture(org, :admin)
      editor = member_scope_fixture(org, :editor)
      [owner_m] = for m <- Orgs.list_members(owner), m.user_id == owner.user.id, do: m
      [editor_m] = for m <- Orgs.list_members(owner), m.user_id == editor.user.id, do: m

      assert {:ok, %{role: :viewer}} = Orgs.update_member_role(admin, editor_m.id, "viewer")
      assert {:error, :forbidden} = Orgs.update_member_role(admin, editor_m.id, :owner)
      assert {:error, :forbidden} = Orgs.update_member_role(admin, owner_m.id, :editor)
      assert {:error, :forbidden} = Orgs.update_member_role(editor, editor_m.id, :admin)
      assert {:error, :invalid_role} = Orgs.update_member_role(admin, editor_m.id, "root")
    end

    test "an org keeps at least one owner", %{owner: owner} do
      [m] = Orgs.list_members(owner)
      assert {:error, :last_owner} = Orgs.update_member_role(owner, m.id, :admin)
      assert {:error, :last_owner} = Orgs.remove_member(owner, m.id)
    end

    test "owners can hand over ownership", %{owner: owner, org: org} do
      other = member_scope_fixture(org, :admin)
      [other_m] = for m <- Orgs.list_members(owner), m.user_id == other.user.id, do: m
      [own_m] = for m <- Orgs.list_members(owner), m.user_id == owner.user.id, do: m

      assert {:ok, _} = Orgs.update_member_role(owner, other_m.id, :owner)
      assert {:ok, %{role: :admin}} = Orgs.update_member_role(owner, own_m.id, :admin)
    end
  end

  describe "invitations" do
    setup do
      admin = org_scope_fixture(:admin)
      %{admin: admin}
    end

    test "invite, email, accept", %{admin: admin} do
      invitee = user_fixture()

      {:ok, invitation} =
        Orgs.invite(admin, %{email: invitee.email, role: :editor}, &"https://x/invitations/#{&1}")

      assert_received {:email, %{subject: "You're invited" <> _} = email}
      assert email.to == [{"", invitee.email}]
      assert [_, token] = Regex.run(~r{invitations/([\w-]+)}, email.text_body)
      assert [%{id: id}] = Orgs.list_pending_invitations(admin)
      assert id == invitation.id

      assert {:ok, org} = Orgs.accept_invitation(invitee, token)
      assert {^org, :editor} = Orgs.get_user_org(invitee, org.id)
      assert Orgs.list_pending_invitations(admin) == []
      assert {:error, :not_found} = Orgs.accept_invitation(invitee, token)
    end

    test "a forwarded invitation cannot be used by someone else", %{admin: admin} do
      {:ok, _} = Orgs.invite(admin, %{email: "someone@example.com", role: :viewer}, & &1)
      assert_received {:email, %{subject: "You're invited" <> _, text_body: body}}
      token = body |> String.split() |> List.last()

      assert {:error, :email_mismatch} = Orgs.accept_invitation(user_fixture(), token)
    end

    test "owner invitations are rejected and editors cannot invite", %{admin: admin} do
      assert {:error, changeset} = Orgs.invite(admin, %{email: "a@b.c", role: :owner}, & &1)
      assert errors_on(changeset).role != []

      editor = member_scope_fixture(admin.org, :editor)
      assert {:error, :forbidden} = Orgs.invite(editor, %{email: "a@b.c", role: :viewer}, & &1)
    end
  end

  describe "tenancy" do
    setup do
      a = org_scope_fixture(:owner)
      b = org_scope_fixture(:owner)
      a_member = member_scope_fixture(a.org, :editor)
      {:ok, invitation} = Orgs.invite(a, %{email: "x@example.com", role: :viewer}, & &1)
      [a_membership] = for m <- Orgs.list_members(a), m.user_id == a_member.user.id, do: m
      %{a: a, b: b, a_membership: a_membership, a_invitation: invitation}
    end

    test "org B cannot see or change org A's members or invitations", ctx do
      refute Enum.any?(Orgs.list_members(ctx.b), &(&1.org_id == ctx.a.org.id))
      refute Enum.any?(Orgs.list_pending_invitations(ctx.b), &(&1.org_id == ctx.a.org.id))

      assert_cross_org_denied(fn ->
        Orgs.update_member_role(ctx.b, ctx.a_membership.id, :viewer)
      end)

      assert_cross_org_denied(fn -> Orgs.remove_member(ctx.b, ctx.a_membership.id) end)
      assert_cross_org_denied(fn -> Orgs.revoke_invitation(ctx.b, ctx.a_invitation.id) end)
    end

    test "users only resolve orgs they belong to", ctx do
      assert Orgs.get_user_org_by_slug(ctx.b.user, ctx.a.org.slug) == nil
      assert Orgs.get_user_org(ctx.b.user, ctx.a.org.id) == nil
    end
  end
end
