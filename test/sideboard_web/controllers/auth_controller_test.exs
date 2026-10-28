defmodule SideboardWeb.AuthControllerTest do
  use SideboardWeb.ConnCase, async: true

  import Sideboard.AccountsFixtures

  alias Sideboard.Accounts

  defp github_auth(uid) do
    %Ueberauth.Auth{
      provider: :github,
      uid: uid,
      info: %Ueberauth.Auth.Info{name: "Octo Cat", nickname: "octocat"},
      credentials: %Ueberauth.Auth.Credentials{token: "gho_test"}
    }
  end

  defp stub_emails(emails) do
    Req.Test.stub(SideboardWeb.ExternalIdentity, fn conn ->
      assert Plug.Conn.get_req_header(conn, "authorization") == ["Bearer gho_test"]
      Req.Test.json(conn, emails)
    end)
  end

  defp run_callback(conn, auth) do
    conn
    |> bypass_through(SideboardWeb.Router, [:browser])
    |> get(~p"/auth/github/callback")
    |> assign(:ueberauth_auth, auth)
    |> SideboardWeb.AuthController.callback(%{})
  end

  test "signs in a new GitHub user with a verified primary email", %{conn: conn} do
    stub_emails([
      %{"email" => "old@example.com", "primary" => false, "verified" => true},
      %{"email" => "octo@example.com", "primary" => true, "verified" => true}
    ])

    conn = run_callback(conn, github_auth(42))

    assert get_session(conn, :user_token)
    assert redirected_to(conn) == ~p"/"
    assert %{name: "Octo Cat"} = Accounts.get_user_by_email("octo@example.com")
  end

  test "refuses a GitHub account whose primary email is unverified", %{conn: conn} do
    user = user_fixture()
    stub_emails([%{"email" => user.email, "primary" => true, "verified" => false}])

    conn = run_callback(conn, github_auth(43))

    refute get_session(conn, :user_token)
    assert redirected_to(conn) == ~p"/users/log-in"
    assert Phoenix.Flash.get(conn.assigns.flash, :error) =~ "isn't verified"
    assert Accounts.list_user_identities(user) == []
  end

  test "a provider failure redirects back to log in", %{conn: conn} do
    conn =
      conn
      |> bypass_through(SideboardWeb.Router, [:browser])
      |> get(~p"/auth/github/callback")
      |> assign(:ueberauth_failure, %Ueberauth.Failure{})
      |> SideboardWeb.AuthController.callback(%{})

    assert redirected_to(conn) == ~p"/users/log-in"
  end
end
