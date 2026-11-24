defmodule SideboardWeb.InvitationDeliveryTest do
  use SideboardWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Sideboard.OrgsFixtures
  alias Sideboard.{Mailer, Orgs}

  test "a failed invitation survives reload and can be retried", %{conn: conn} do
    scope = org_scope_fixture(:admin)
    config = Application.fetch_env!(:sideboard, Mailer)
    on_exit(fn -> Application.put_env(:sideboard, Mailer, config) end)
    Application.put_env(:sideboard, Mailer, adapter: Sideboard.Mailer.Unconfigured)

    conn = log_in_user(conn, scope.user)
    members = ~p"/o/#{scope.org.slug}/settings/members"
    {:ok, view, _} = live(conn, members)

    view
    |> form("#invite-form", invitation: %{email: "reviewer@example.com", role: "viewer"})
    |> render_submit()

    assert has_element?(view, "#flash-error", "Email delivery failed")
    assert [%{id: id, delivery_status: :failed}] = Orgs.list_pending_invitations(scope)

    {:ok, view, _} = live(conn, members)
    assert has_element?(view, "#invitation-#{id}", "Delivery failed")
    Application.put_env(:sideboard, Mailer, config)
    view |> element("#resend-invitation-#{id}") |> render_click()
    assert has_element?(view, "#flash-info", "Invitation sent")
    assert [%{id: ^id, delivery_status: :sent}] = Orgs.list_pending_invitations(scope)
  end

  test "resend keeps existing links and expiry and shares their revocation" do
    scope = org_scope_fixture(:admin)

    assert {:ok, invitation} =
             Orgs.invite(scope, %{email: "test@example.com", role: :viewer}, & &1)

    assert_received {:email, %{subject: "You're invited" <> _, text_body: first_email}}
    first_token = first_email |> String.split() |> List.last()

    assert {:error, :not_found} =
             Orgs.resend_invitation(org_scope_fixture(:admin), invitation.id, & &1)

    assert {:error, :forbidden} =
             Orgs.resend_invitation(member_scope_fixture(scope.org, :viewer), invitation.id, & &1)

    assert {:ok, resent} = Orgs.resend_invitation(scope, invitation.id, & &1)
    assert resent.expires_at == invitation.expires_at
    assert_received {:email, %{subject: "You're invited" <> _, text_body: next_email}}
    next_token = next_email |> String.split() |> List.last()
    assert {:ok, _} = Orgs.get_invitation_by_token(first_token)
    assert {:ok, _} = Orgs.get_invitation_by_token(next_token)
    assert {:ok, _} = Orgs.revoke_invitation(scope, invitation.id)
    assert {:error, :not_found} = Orgs.get_invitation_by_token(first_token)
    assert {:error, :not_found} = Orgs.get_invitation_by_token(next_token)
    assert {:error, :not_found} = Orgs.resend_invitation(scope, invitation.id, & &1)
  end
end
