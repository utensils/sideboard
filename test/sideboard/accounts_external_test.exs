defmodule Sideboard.AccountsExternalTest do
  use Sideboard.DataCase, async: true

  import Sideboard.AccountsFixtures

  alias Sideboard.Accounts
  alias Sideboard.Accounts.UserToken
  alias Sideboard.Orgs

  defp external(attrs) do
    Enum.into(attrs, %{
      provider: "github",
      uid: "#{System.unique_integer([:positive])}",
      email: unique_user_email(),
      email_verified: true,
      name: "Grace Hopper",
      avatar_url: nil
    })
  end

  test "creates a confirmed user with a personal workspace" do
    assert {:ok, user} = Accounts.login_or_register_external(external(%{}))
    assert user.confirmed_at

    assert [{%{personal: true, name: "Grace Hopper's workspace"}, :owner}] =
             Orgs.list_user_orgs(user)
  end

  test "the same identity logs in the same user" do
    ext = external(%{})
    {:ok, user} = Accounts.login_or_register_external(ext)

    assert {:ok, ^user} =
             Accounts.login_or_register_external(%{ext | email: "changed@example.com"})
  end

  test "links to an existing user by verified email" do
    user = user_fixture()
    assert {:ok, linked} = Accounts.login_or_register_external(external(%{email: user.email}))
    assert linked.id == user.id
    assert [%{provider: "github"}] = Accounts.list_user_identities(user)
  end

  test "never links or creates with an unverified email" do
    user = user_fixture()

    assert {:error, :unverified_email} =
             Accounts.login_or_register_external(
               external(%{email: user.email, email_verified: false})
             )

    assert Accounts.list_user_identities(user) == []
  end

  test "linking to an unconfirmed account wipes the pre-registered password and sessions" do
    squatter = unconfirmed_user_fixture()

    squatter =
      Repo.update!(Ecto.Changeset.change(squatter, hashed_password: Bcrypt.hash_pwd_salt("pw")))

    _token = Accounts.generate_user_session_token(squatter)

    assert {:ok, user} = Accounts.login_or_register_external(external(%{email: squatter.email}))
    assert user.id == squatter.id
    assert user.hashed_password == nil
    assert user.confirmed_at
    assert Repo.all(from t in UserToken, where: t.user_id == ^user.id) == []
  end
end
