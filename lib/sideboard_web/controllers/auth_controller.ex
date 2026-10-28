defmodule SideboardWeb.AuthController do
  @moduledoc """
  Ueberauth callbacks for GitHub and Google logins.
  """
  use SideboardWeb, :controller

  plug Ueberauth

  alias Sideboard.Accounts
  alias SideboardWeb.{ExternalIdentity, UserAuth}

  # Ueberauth handles the request phase for known providers and halts.
  def request(conn, _params) do
    conn
    |> put_flash(:error, "Unknown sign-in provider.")
    |> redirect(to: ~p"/users/log-in")
  end

  def callback(%{assigns: %{ueberauth_failure: _failure}} = conn, _params) do
    conn
    |> put_flash(:error, "Sign-in was cancelled or failed. Please try again.")
    |> redirect(to: ~p"/users/log-in")
  end

  def callback(%{assigns: %{ueberauth_auth: auth}} = conn, _params) do
    with {:ok, external} <- ExternalIdentity.from_auth(auth),
         {:ok, user} <- Accounts.login_or_register_external(external) do
      conn
      |> put_flash(:info, "Welcome!")
      |> UserAuth.log_in_user(user, %{"remember_me" => "true"})
    else
      {:error, :unverified_email} ->
        conn
        |> put_flash(
          :error,
          "Your #{provider_name(auth.provider)} email isn't verified. Verify it there, or sign in with a magic link."
        )
        |> redirect(to: ~p"/users/log-in")

      {:error, _reason} ->
        conn
        |> put_flash(:error, "We couldn't sign you in with #{provider_name(auth.provider)}.")
        |> redirect(to: ~p"/users/log-in")
    end
  end

  defp provider_name(:github), do: "GitHub"
  defp provider_name(:google), do: "Google"
  defp provider_name(other), do: to_string(other)
end
