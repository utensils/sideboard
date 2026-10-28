defmodule Sideboard.PolicyTest do
  use ExUnit.Case, async: true

  alias Sideboard.Accounts.Scope
  alias Sideboard.Orgs.Organization
  alias Sideboard.Policy

  defp scope(role, grants \\ nil) do
    %Scope{
      user: %Sideboard.Accounts.User{id: 1},
      org: %Organization{id: 1},
      role: role,
      grants: grants
    }
  end

  test "role ranks gate actions for humans" do
    assert Policy.can?(scope(:viewer), :read)
    assert Policy.can?(scope(:viewer), :comment)
    refute Policy.can?(scope(:viewer), :write)
    assert Policy.can?(scope(:editor), :write)
    refute Policy.can?(scope(:editor), :manage_members)
    assert Policy.can?(scope(:admin), :manage_members)
    refute Policy.can?(scope(:admin), :delete_org)
    assert Policy.can?(scope(:owner), :delete_org)
  end

  test "agents need both the role and the granted scope" do
    assert Policy.authorize(scope(:editor, ["artifacts:read"]), :write) ==
             {:error, :insufficient_scope}

    assert Policy.authorize(scope(:editor, ["artifacts:write"]), :write) == :ok
    assert Policy.authorize(scope(:viewer, ["artifacts:write"]), :write) == {:error, :forbidden}

    assert Policy.authorize(scope(:owner, Policy.oauth_scopes()), :manage_members) ==
             {:error, :forbidden}
  end

  test "scopes without an org are denied" do
    assert Policy.authorize(%Scope{user: %Sideboard.Accounts.User{}}, :read) ==
             {:error, :forbidden}

    assert Policy.authorize(nil, :read) == {:error, :forbidden}
  end
end
