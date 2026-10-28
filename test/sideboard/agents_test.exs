defmodule Sideboard.AgentsTest do
  use Sideboard.DataCase, async: true

  import Sideboard.AgentsFixtures
  import Sideboard.OrgsFixtures

  alias Sideboard.Agents
  alias Sideboard.Agents.ApiToken
  alias Sideboard.Orgs

  setup do
    %{scope: org_scope_fixture(:editor)}
  end

  describe "create_api_token/2" do
    test "returns the raw token once and stores only its hash", %{scope: scope} do
      assert {:ok, "sb_pat_" <> _ = raw, token} =
               Agents.create_api_token(scope, %{name: "Claude", scopes: ["artifacts:read"]})

      assert token.token_hash == :crypto.hash(:sha256, raw)
      assert token.token_prefix == String.slice(raw, 0, 12)
      refute Repo.get!(ApiToken, token.id) |> Map.values() |> Enum.member?(raw)

      token = Repo.preload(token, agent: :user)
      assert token.agent.name == "Claude"
      assert token.agent.kind == :api_token
      assert Agents.label(token.agent) =~ ~r/^Claude \(.+'s\)$/
    end

    test "validates name and scopes", %{scope: scope} do
      assert {:error, changeset} = Agents.create_api_token(scope, %{name: "", scopes: []})
      assert %{name: [_], scopes: [_]} = errors_on(changeset)

      assert {:error, changeset} =
               Agents.create_api_token(scope, %{name: "x", scopes: ["admin:everything"]})

      assert errors_on(changeset).scopes != []
    end

    test "agents can't mint tokens", %{scope: scope} do
      {:ok, agent_scope} = scope |> api_token_fixture() |> Agents.authenticate_api_token()
      assert {:error, :forbidden} = Agents.create_api_token(agent_scope, %{name: "x"})
    end
  end

  describe "authenticate_api_token/1" do
    test "acts as the user with the token's scopes and current role", %{scope: scope} do
      raw = api_token_fixture(scope, scopes: ["artifacts:read"])
      assert {:ok, agent_scope} = Agents.authenticate_api_token(raw)
      assert agent_scope.user.id == scope.user.id
      assert agent_scope.org.id == scope.org.id
      assert agent_scope.role == :editor
      assert agent_scope.grants == ["artifacts:read"]
      assert agent_scope.agent.name == "Claude"
    end

    test "follows role changes and removal immediately", %{scope: scope} do
      raw = api_token_fixture(scope)
      owner = Orgs.list_members(%{scope | role: :owner})
      [membership] = Enum.filter(owner, &(&1.user_id == scope.user.id))

      Repo.update!(Ecto.Changeset.change(membership, role: :viewer))
      assert {:ok, %{role: :viewer}} = Agents.authenticate_api_token(raw)

      Repo.delete!(membership)
      assert {:error, :invalid} = Agents.authenticate_api_token(raw)
    end

    test "rejects revoked, expired and unknown tokens", %{scope: scope} do
      raw = api_token_fixture(scope)
      [token] = Agents.list_api_tokens(scope)
      assert {:ok, _} = Agents.revoke_api_token(scope, token.id)
      assert {:error, :invalid} = Agents.authenticate_api_token(raw)
      assert Agents.list_api_tokens(scope) == []

      past = DateTime.add(DateTime.utc_now(:second), -60)
      expired = api_token_fixture(scope, expires_at: past)
      assert {:error, :invalid} = Agents.authenticate_api_token(expired)

      assert {:error, :invalid} = Agents.authenticate_api_token("sb_pat_nope")
      assert {:error, :invalid} = Agents.authenticate_api_token("not-a-token")
    end

    test "records usage without writing on every call", %{scope: scope} do
      raw = api_token_fixture(scope)
      {:ok, _} = Agents.authenticate_api_token(raw)
      [%{last_used_at: %DateTime{} = first}] = Agents.list_api_tokens(scope)

      {:ok, _} = Agents.authenticate_api_token(raw)
      assert [%{last_used_at: ^first}] = Agents.list_api_tokens(scope)
    end
  end

  test "tokens and revocation are per user and org", %{scope: scope} do
    _raw = api_token_fixture(scope)
    [token] = Agents.list_api_tokens(scope)

    teammate = member_scope_fixture(scope.org, :admin)
    stranger = org_scope_fixture()

    assert Agents.list_api_tokens(teammate) == []
    assert Agents.list_api_tokens(stranger) == []
    assert {:error, :not_found} = Agents.revoke_api_token(teammate, token.id)
    assert {:error, :not_found} = Agents.revoke_api_token(stranger, token.id)
  end
end
