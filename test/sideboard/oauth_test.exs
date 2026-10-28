defmodule Sideboard.OAuthTest do
  use Sideboard.DataCase, async: true

  import Sideboard.OAuthFixtures
  import Sideboard.OrgsFixtures
  import Sideboard.Tenancy

  alias Sideboard.{OAuth, Orgs, Repo}
  alias Sideboard.OAuth.{Client, Token}

  setup do
    %{scope: org_scope_fixture(:editor)}
  end

  defp exchange_params(client, code, verifier, overrides \\ %{}) do
    Map.merge(
      %{
        "grant_type" => "authorization_code",
        "code" => code,
        "client_id" => client.client_id,
        "redirect_uri" => redirect_uri(),
        "code_verifier" => verifier,
        "resource" => SideboardMCP.resource_url()
      },
      overrides
    )
  end

  defp code_fixture(scope, client) do
    {verifier, challenge} = pkce_pair()

    {:ok, request} =
      OAuth.validate_authorization_request(authorize_params(client.client_id, challenge))

    {:ok, code} = OAuth.authorize(scope.user, scope.org.id, request, request.scopes)
    {code, verifier}
  end

  defp refresh_params(tokens, overrides \\ %{}) do
    Map.merge(
      %{
        "grant_type" => "refresh_token",
        "refresh_token" => tokens.refresh_token,
        "client_id" => tokens.client.client_id
      },
      overrides
    )
  end

  describe "resolve_client/1" do
    test "fetches a metadata document once and serves it from cache" do
      test_pid = self()

      Req.Test.stub(Sideboard.OAuth.CIMD, fn conn ->
        send(test_pid, :fetched)

        Req.Test.json(conn, %{
          "client_id" => cimd_url(),
          "client_name" => "Example Agent",
          "redirect_uris" => ["http://127.0.0.1/callback"]
        })
      end)

      assert {:ok, %Client{kind: :cimd, client_name: "Example Agent"}} =
               OAuth.resolve_client(cimd_url())

      assert_received :fetched

      assert {:ok, _} = OAuth.resolve_client(cimd_url())
      refute_received :fetched
    end

    test "refetches once the cache expires" do
      stub_cimd()
      {:ok, client} = OAuth.resolve_client(cimd_url())

      Repo.update!(
        Ecto.Changeset.change(client, expires_at: DateTime.add(DateTime.utc_now(:second), -1))
      )

      stub_cimd(%{"client_name" => "Renamed Agent"})

      assert {:ok, %Client{client_name: "Renamed Agent"}} = OAuth.resolve_client(cimd_url())
    end

    test "doesn't cache failed fetches" do
      Req.Test.stub(Sideboard.OAuth.CIMD, &Plug.Conn.send_resp(&1, 500, "down"))
      assert OAuth.resolve_client(cimd_url()) == {:error, :fetch_failed}
      refute Repo.get_by(Client, client_id: cimd_url())

      stub_cimd()
      assert {:ok, _} = OAuth.resolve_client(cimd_url())
    end

    test "unknown non-URL client ids are rejected" do
      assert OAuth.resolve_client("sb_dcr_nope") == {:error, :invalid_client}
      assert OAuth.resolve_client(nil) == {:error, :invalid_client}
    end
  end

  describe "register_client/1" do
    test "registers a public client" do
      assert {:ok, %Client{kind: :dcr, client_id: "sb_dcr_" <> _}} =
               OAuth.register_client(%{
                 "client_name" => "Inspector",
                 "redirect_uris" => ["http://localhost:6274/oauth/callback"]
               })
    end

    test "refuses confidential clients and bad redirect URIs" do
      ok = %{"redirect_uris" => ["https://app.example/cb"]}

      assert {:error, "invalid_redirect_uri", _} = OAuth.register_client(%{})

      assert {:error, "invalid_redirect_uri", _} =
               OAuth.register_client(%{"redirect_uris" => ["http://app.example/cb"]})

      assert {:error, "invalid_redirect_uri", _} =
               OAuth.register_client(%{"redirect_uris" => ["app://cb"]})

      assert {:error, "invalid_client_metadata", _} =
               OAuth.register_client(
                 Map.put(ok, "token_endpoint_auth_method", "client_secret_basic")
               )

      assert {:error, "invalid_client_metadata", _} =
               OAuth.register_client(Map.put(ok, "grant_types", ["client_credentials"]))

      assert {:error, "invalid_client_metadata", _} =
               OAuth.register_client(Map.put(ok, "response_types", ["token"]))
    end
  end

  describe "validate_authorization_request/1" do
    setup do
      {_verifier, challenge} = pkce_pair()
      %{client: dcr_client_fixture(), challenge: challenge}
    end

    test "accepts a well-formed request", %{client: client, challenge: challenge} do
      assert {:ok, request} =
               OAuth.validate_authorization_request(authorize_params(client.client_id, challenge))

      assert request.scopes == Sideboard.Policy.oauth_scopes()
      assert request.resource == SideboardMCP.resource_url()
    end

    test "client and redirect URI problems are never redirected", %{
      client: client,
      challenge: challenge
    } do
      params = authorize_params(client.client_id, challenge)

      assert {:error, :client, :invalid_client} =
               OAuth.validate_authorization_request(%{params | "client_id" => "sb_dcr_unknown"})

      for uri <- ["https://evil.example/cb", "http://127.0.0.1:4567/other", nil] do
        assert {:error, :client, :invalid_redirect_uri} =
                 OAuth.validate_authorization_request(%{params | "redirect_uri" => uri})
      end
    end

    test "other problems go back to the client", %{client: client, challenge: challenge} do
      params = authorize_params(client.client_id, challenge)

      cases = [
        {%{"response_type" => "token"}, "unsupported_response_type"},
        {%{"code_challenge" => nil}, "invalid_request"},
        {%{"code_challenge" => "short"}, "invalid_request"},
        {%{"code_challenge_method" => "plain"}, "invalid_request"},
        {%{"code_challenge_method" => nil}, "invalid_request"},
        {%{"resource" => nil}, "invalid_target"},
        {%{"resource" => "https://other.example/mcp"}, "invalid_target"},
        {%{"resource" => SideboardMCP.resource_url() <> "#frag"}, "invalid_target"},
        {%{"scope" => "admin"}, "invalid_scope"}
      ]

      for {override, error} <- cases do
        assert {:error, :redirect, uri, ^error, _} =
                 OAuth.validate_authorization_request(Map.merge(params, override)),
               inspect(override)

        assert uri == redirect_uri()
      end
    end

    test "resource comparison ignores case in scheme and host and a trailing slash", %{
      client: client,
      challenge: challenge
    } do
      %URI{} = uri = URI.parse(SideboardMCP.resource_url())

      shouting =
        URI.to_string(%{uri | scheme: String.upcase(uri.scheme), host: String.upcase(uri.host)}) <>
          "/"

      assert {:ok, _} =
               OAuth.validate_authorization_request(
                 authorize_params(client.client_id, challenge, %{"resource" => shouting})
               )
    end

    test "unknown scopes are dropped and a missing scope means all", %{
      client: client,
      challenge: challenge
    } do
      {:ok, request} =
        OAuth.validate_authorization_request(
          authorize_params(client.client_id, challenge, %{
            "scope" => "artifacts:read offline_access"
          })
        )

      assert request.scopes == ["artifacts:read"]

      {:ok, request} =
        OAuth.validate_authorization_request(
          Map.delete(authorize_params(client.client_id, challenge), "scope")
        )

      assert request.scopes == Sideboard.Policy.oauth_scopes()
    end
  end

  describe "authorize/4" do
    test "requires membership and at least one approved scope", %{scope: scope} do
      client = dcr_client_fixture()
      {_v, challenge} = pkce_pair()

      {:ok, request} =
        OAuth.validate_authorization_request(authorize_params(client.client_id, challenge))

      other_org = org_fixture()

      assert OAuth.authorize(scope.user, other_org.id, request, request.scopes) ==
               {:error, :not_member}

      assert OAuth.authorize(scope.user, scope.org.id, request, []) == {:error, :no_scopes}
      assert OAuth.authorize(scope.user, scope.org.id, request, ["admin"]) == {:error, :no_scopes}
    end
  end

  describe "authorization code exchange" do
    setup %{scope: scope} do
      client = dcr_client_fixture()
      {code, verifier} = code_fixture(scope, client)
      %{client: client, code: code, verifier: verifier}
    end

    test "issues an access and refresh token pair", %{
      client: client,
      code: code,
      verifier: verifier
    } do
      assert {:ok, tokens} = OAuth.token(exchange_params(client, code, verifier))
      assert "sb_at_" <> _ = tokens.access_token
      assert "sb_rt_" <> _ = tokens.refresh_token
      assert tokens.token_type == "Bearer"
      assert tokens.expires_in == 3600
      assert tokens.scope == "artifacts:read artifacts:write comments:write"
    end

    test "creates one agent and one grant per user, org and client", %{
      scope: scope,
      client: client,
      code: code,
      verifier: verifier
    } do
      {:ok, _} = OAuth.token(exchange_params(client, code, verifier))
      {code2, verifier2} = code_fixture(scope, client)
      {:ok, _} = OAuth.token(exchange_params(client, code2, verifier2))

      assert [grant] = OAuth.list_grants(scope)
      assert grant.agent.name == "Test Agent"
      assert grant.agent.kind == :oauth_client
    end

    test "a code works once; replaying it revokes the tokens it produced", %{
      client: client,
      code: code,
      verifier: verifier
    } do
      {:ok, tokens} = OAuth.token(exchange_params(client, code, verifier))
      assert {:ok, _} = OAuth.authenticate_access_token(tokens.access_token)

      assert {:error, "invalid_grant", _} = OAuth.token(exchange_params(client, code, verifier))
      assert OAuth.authenticate_access_token(tokens.access_token) == {:error, :invalid}

      assert {:error, "invalid_grant", _} =
               OAuth.token(refresh_params(Map.put(tokens, :client, client)))
    end

    test "codes expire after 60 seconds", %{client: client, code: code, verifier: verifier} do
      Repo.update_all(Sideboard.OAuth.AuthorizationCode,
        set: [expires_at: DateTime.add(DateTime.utc_now(:second), -1)]
      )

      assert {:error, "invalid_grant", "authorization code expired"} =
               OAuth.token(exchange_params(client, code, verifier))
    end

    test "client, redirect URI, verifier and resource must all match", %{
      client: client,
      code: code,
      verifier: verifier
    } do
      other = dcr_client_fixture()
      {other_verifier, _} = pkce_pair()

      assert {:error, "invalid_grant", _} =
               OAuth.token(
                 exchange_params(client, code, verifier, %{"client_id" => other.client_id})
               )

      assert {:error, "invalid_grant", _} =
               OAuth.token(
                 exchange_params(client, code, verifier, %{
                   "redirect_uri" => "http://127.0.0.1:1/callback"
                 })
               )

      assert {:error, "invalid_grant", _} =
               OAuth.token(
                 exchange_params(client, code, verifier, %{"code_verifier" => other_verifier})
               )

      assert {:error, "invalid_grant", _} =
               OAuth.token(exchange_params(client, code, verifier, %{"code_verifier" => nil}))

      assert {:error, "invalid_target", _} =
               OAuth.token(
                 exchange_params(client, code, verifier, %{
                   "resource" => "https://other.example/mcp"
                 })
               )

      assert {:error, "invalid_target", _} =
               OAuth.token(exchange_params(client, code, verifier, %{"resource" => nil}))

      # None of the failures consumed the code.
      assert {:ok, _} = OAuth.token(exchange_params(client, code, verifier))
    end

    test "fails if the user left the org", %{
      scope: scope,
      client: client,
      code: code,
      verifier: verifier
    } do
      remove_member(scope)
      assert {:error, "invalid_grant", _} = OAuth.token(exchange_params(client, code, verifier))
    end

    test "unknown grant types and codes are rejected" do
      assert {:error, "unsupported_grant_type", _} = OAuth.token(%{"grant_type" => "password"})
      assert {:error, "invalid_request", _} = OAuth.token(%{})

      assert {:error, "invalid_grant", _} =
               OAuth.token(%{"grant_type" => "authorization_code", "code" => "sb_ac_nope"})
    end
  end

  describe "refresh" do
    setup %{scope: scope} do
      %{tokens: oauth_tokens_fixture(scope)}
    end

    test "rotates the refresh token", %{tokens: tokens} do
      assert {:ok, new} = OAuth.token(refresh_params(tokens))
      assert new.refresh_token != tokens.refresh_token
      assert {:ok, _} = OAuth.authenticate_access_token(new.access_token)
      assert {:ok, _} = OAuth.token(refresh_params(Map.put(new, :client, tokens.client)))
    end

    test "reusing a rotated refresh token revokes that authorization's tokens", %{
      scope: scope,
      tokens: tokens
    } do
      other_session = oauth_tokens_fixture(scope, client: tokens.client)
      {:ok, new} = OAuth.token(refresh_params(tokens))

      assert {:error, "invalid_grant", "refresh token already used"} =
               OAuth.token(refresh_params(tokens))

      assert OAuth.authenticate_access_token(new.access_token) == {:error, :invalid}

      assert {:error, "invalid_grant", _} =
               OAuth.token(refresh_params(Map.put(new, :client, tokens.client)))

      # The same client signed in elsewhere is unaffected.
      assert {:ok, _} = OAuth.authenticate_access_token(other_session.access_token)
    end

    test "can narrow but not widen scopes", %{tokens: tokens} do
      assert {:ok, %{scope: "artifacts:read"} = narrowed} =
               OAuth.token(refresh_params(tokens, %{"scope" => "artifacts:read"}))

      assert {:error, "invalid_scope", _} =
               OAuth.token(
                 refresh_params(Map.put(narrowed, :client, tokens.client), %{
                   "scope" => "artifacts:read artifacts:write"
                 })
               )
    end

    test "must come from the same client and name this resource", %{tokens: tokens} do
      other = dcr_client_fixture()

      assert {:error, "invalid_grant", _} =
               OAuth.token(refresh_params(tokens, %{"client_id" => other.client_id}))

      assert {:error, "invalid_target", _} =
               OAuth.token(refresh_params(tokens, %{"resource" => "https://other.example/mcp"}))

      assert {:ok, _} =
               OAuth.token(refresh_params(tokens, %{"resource" => SideboardMCP.resource_url()}))
    end

    test "expired refresh tokens are rejected", %{tokens: tokens} do
      Repo.update_all(Token, set: [expires_at: DateTime.add(DateTime.utc_now(:second), -1)])
      assert {:error, "invalid_grant", _} = OAuth.token(refresh_params(tokens))
    end
  end

  describe "authenticate_access_token/1" do
    test "acts as the user's current role with the token's scopes", %{scope: scope} do
      tokens = oauth_tokens_fixture(scope, scopes: ["artifacts:read"])

      assert {:ok, agent_scope} = OAuth.authenticate_access_token(tokens.access_token)
      assert agent_scope.user.id == scope.user.id
      assert agent_scope.org.id == scope.org.id
      assert agent_scope.role == :editor
      assert agent_scope.grants == ["artifacts:read"]
      assert agent_scope.agent.kind == :oauth_client

      member_scope_fixture(scope.org, :viewer, scope.user)
      assert {:ok, %{role: :viewer}} = OAuth.authenticate_access_token(tokens.access_token)

      remove_member(scope)
      assert OAuth.authenticate_access_token(tokens.access_token) == {:error, :invalid}
    end

    test "rejects tokens issued for another resource", %{scope: scope} do
      tokens = oauth_tokens_fixture(scope)
      Repo.update_all(Token, set: [resource: "https://other.example/mcp"])
      assert OAuth.authenticate_access_token(tokens.access_token) == {:error, :invalid}
    end

    test "rejects expired, refresh and unknown tokens", %{scope: scope} do
      tokens = oauth_tokens_fixture(scope)
      assert OAuth.authenticate_access_token(tokens.refresh_token) == {:error, :invalid}
      assert OAuth.authenticate_access_token("sb_at_nope") == {:error, :invalid}

      Repo.update_all(Token, set: [expires_at: DateTime.add(DateTime.utc_now(:second), -1)])
      assert OAuth.authenticate_access_token(tokens.access_token) == {:error, :invalid}
    end
  end

  describe "revoke/1" do
    test "revoking a refresh token revokes its access tokens", %{scope: scope} do
      tokens = oauth_tokens_fixture(scope)
      client_id = tokens.client.client_id

      assert OAuth.revoke(%{"token" => tokens.refresh_token, "client_id" => client_id}) == :ok
      assert OAuth.authenticate_access_token(tokens.access_token) == {:error, :invalid}
      assert {:error, "invalid_grant", _} = OAuth.token(refresh_params(tokens))
    end

    test "revoking an access token leaves the refresh token", %{scope: scope} do
      tokens = oauth_tokens_fixture(scope)

      assert OAuth.revoke(%{
               "token" => tokens.access_token,
               "client_id" => tokens.client.client_id
             }) == :ok

      assert OAuth.authenticate_access_token(tokens.access_token) == {:error, :invalid}
      assert {:ok, _} = OAuth.token(refresh_params(tokens))
    end

    test "ignores unknown tokens and other clients' tokens", %{scope: scope} do
      tokens = oauth_tokens_fixture(scope)
      other = dcr_client_fixture()

      assert OAuth.revoke(%{"token" => "sb_at_nope"}) == :ok

      assert OAuth.revoke(%{"token" => tokens.access_token, "client_id" => other.client_id}) ==
               :ok

      assert {:ok, _} = OAuth.authenticate_access_token(tokens.access_token)
      assert {:error, "invalid_request", _} = OAuth.revoke(%{})
    end
  end

  describe "grants" do
    test "revoke_grant/2 disconnects the agent everywhere", %{scope: scope} do
      tokens = oauth_tokens_fixture(scope)
      [grant] = OAuth.list_grants(scope)

      assert {:ok, _} = OAuth.revoke_grant(scope, grant.id)
      assert OAuth.list_grants(scope) == []
      assert OAuth.authenticate_access_token(tokens.access_token) == {:error, :invalid}
      assert {:error, "invalid_grant", _} = OAuth.token(refresh_params(tokens))
    end

    test "re-authorizing after a revoke reconnects without reviving old tokens", %{scope: scope} do
      old = oauth_tokens_fixture(scope)
      [grant] = OAuth.list_grants(scope)
      {:ok, _} = OAuth.revoke_grant(scope, grant.id)

      new = oauth_tokens_fixture(scope, client: old.client)
      assert [_] = OAuth.list_grants(scope)
      assert {:ok, _} = OAuth.authenticate_access_token(new.access_token)
      assert OAuth.authenticate_access_token(old.access_token) == {:error, :invalid}
    end

    test "grants are personal and per org", %{scope: scope} do
      oauth_tokens_fixture(scope)
      [grant] = OAuth.list_grants(scope)

      other_org = org_scope_fixture()
      assert_cross_org_denied(fn -> OAuth.list_grants(other_org) end)
      assert_cross_org_denied(fn -> OAuth.revoke_grant(other_org, grant.id) end)

      colleague = member_scope_fixture(scope.org, :admin)
      assert OAuth.list_grants(colleague) == []
      assert OAuth.revoke_grant(colleague, grant.id) == {:error, :not_found}
    end
  end

  defp remove_member(scope) do
    Repo.delete_all(
      from m in Orgs.Membership, where: m.org_id == ^scope.org.id and m.user_id == ^scope.user.id
    )
  end
end
