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
      |> from({"Sideboard", "contact@example.com"})
      |> subject("You're invited to #{org.name} on Sideboard")
      |> text_body("""
      Hi,

      #{inviter.email} invited you to join #{org.name} on Sideboard as #{invitation.role}.

      Accept the invitation here (the link expires in 7 days):

      #{url}
      """)

    with {:ok, _metadata} <- Mailer.deliver(email), do: {:ok, email}
  end
end
