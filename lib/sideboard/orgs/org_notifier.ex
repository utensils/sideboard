defmodule Sideboard.Orgs.OrgNotifier do
  @moduledoc """
  Emails sent on behalf of an organization.
  """
  import Swoosh.Email

  alias Sideboard.Mailer

  def deliver_invitation(invitation, org, inviter, url) do
    email =
      new()
      |> to(invitation.email)
      |> from(Mailer.sender())
      |> subject("You're invited to #{org.name} on Sideboard")
      |> text_body("""
      Hi,

      #{inviter.email} invited you to join #{org.name} on Sideboard as #{invitation.role}.

      Accept the invitation before #{DateTime.to_iso8601(invitation.expires_at)}:

      #{url}
      """)

    with {:ok, _metadata} <- Mailer.deliver(email), do: {:ok, email}
  end
end
