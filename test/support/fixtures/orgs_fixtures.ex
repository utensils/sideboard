defmodule Sideboard.OrgsFixtures do
  @moduledoc """
  Test helpers for organizations, memberships and org-bound scopes.
  """

  alias Sideboard.Accounts.Scope
  alias Sideboard.AccountsFixtures
  alias Sideboard.Orgs
  alias Sideboard.Orgs.Membership
  alias Sideboard.Repo

  def org_fixture(owner \\ nil, attrs \\ %{}) do
    owner = owner || AccountsFixtures.user_fixture()
    attrs = Enum.into(attrs, %{name: "Org #{System.unique_integer([:positive])}"})
    {:ok, org} = Orgs.create_org(owner, attrs)
    org
  end

  @doc """
  Adds `user` to `org` with `role` and returns the scope for that member.
  """
  def member_scope_fixture(org, role, user \\ nil) do
    user = user || AccountsFixtures.user_fixture()

    Repo.insert!(%Membership{org_id: org.id, user_id: user.id, role: role},
      on_conflict: [set: [role: role]],
      conflict_target: [:org_id, :user_id]
    )

    user |> Scope.for_user() |> Scope.put_org(org, role)
  end

  @doc """
  A fresh org with an owner, returned as the owner's scope.
  """
  def org_scope_fixture(role \\ :owner) do
    owner = AccountsFixtures.user_fixture()
    org = org_fixture(owner)

    case role do
      :owner -> owner |> Scope.for_user() |> Scope.put_org(org, :owner)
      role -> member_scope_fixture(org, role)
    end
  end
end
