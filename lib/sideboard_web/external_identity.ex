defmodule SideboardWeb.ExternalIdentity do
  @moduledoc """
  Normalizes an `Ueberauth.Auth` into the map `Sideboard.Accounts` expects,
  including whether the provider vouches for the email.

  GitHub's profile email is not necessarily verified, so for GitHub we ask the
  `/user/emails` API (allowed by the `user:email` scope) and only trust a
  primary address marked verified.
  """

  @github_emails_url "https://api.github.com/user/emails"

  def from_auth(%Ueberauth.Auth{provider: :google} = auth) do
    raw = auth.extra.raw_info.user

    {:ok,
     %{
       provider: "google",
       uid: to_string(auth.uid),
       email: auth.info.email,
       email_verified: raw["email_verified"] in [true, "true"],
       name: auth.info.name,
       avatar_url: auth.info.image
     }}
  end

  def from_auth(%Ueberauth.Auth{provider: :github} = auth) do
    with {:ok, email} <- github_verified_primary_email(auth.credentials.token) do
      {:ok,
       %{
         provider: "github",
         uid: to_string(auth.uid),
         email: email,
         email_verified: email != nil,
         name: auth.info.name || auth.info.nickname,
         avatar_url: auth.info.image
       }}
    end
  end

  def from_auth(_auth), do: {:error, :unsupported_provider}

  defp github_verified_primary_email(token) do
    req =
      Req.new(
        url: @github_emails_url,
        auth: {:bearer, token},
        headers: [accept: "application/vnd.github+json"],
        retry: false
      )
      |> Req.merge(Application.get_env(:sideboard, :github_req_options, []))

    case Req.get(req) do
      {:ok, %{status: 200, body: emails}} when is_list(emails) ->
        {:ok,
         Enum.find_value(emails, fn e ->
           if e["primary"] && e["verified"], do: e["email"]
         end)}

      _ ->
        {:error, :github_unavailable}
    end
  end
end
