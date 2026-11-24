defmodule SideboardWeb.UserLive.EmailDeliveryTest do
  use SideboardWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Sideboard.AccountsFixtures
  alias Sideboard.{Accounts, Mailer}

  defp disable_email do
    config = Application.fetch_env!(:sideboard, Mailer)
    on_exit(fn -> Application.put_env(:sideboard, Mailer, config) end)
    Application.put_env(:sideboard, Mailer, adapter: Mailer.Unconfigured)
  end

  test "registration preserves the account and offers a new confirmation link", %{conn: conn} do
    disable_email()
    email = unique_user_email()
    {:ok, view, _} = live(conn, ~p"/users/register")

    {:ok, login, _} =
      view
      |> form("#registration_form", user: %{email: email})
      |> render_submit()
      |> follow_redirect(conn, ~p"/users/log-in")

    assert has_element?(login, "#flash-error", "request a new link")
    assert has_element?(login, "#login_form_magic input[value='#{email}']")
    assert Accounts.get_user_by_email(email)
  end

  test "settings preserves an unsent address change for retry", %{conn: conn} do
    user = user_fixture()
    disable_email()
    new_email = unique_user_email()
    {:ok, view, _} = conn |> log_in_user(user) |> live(~p"/users/settings")
    view |> form("#email_form", user: %{email: new_email}) |> render_submit()
    assert has_element?(view, "#flash-error", "try again")
    assert has_element?(view, "#email_form input[value='#{new_email}']")
    assert Accounts.get_user!(user.id).email == user.email
  end
end
