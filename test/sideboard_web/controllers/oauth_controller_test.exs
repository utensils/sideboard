defmodule SideboardWeb.OAuthControllerTest do
  use SideboardWeb.ConnCase, async: true

  import Sideboard.AccountsFixtures
  import Sideboard.OAuthFixtures
  import Sideboard.OrgsFixtures

  alias Sideboard.OAuth

  defp location_params(conn) do
    [location] = get_resp_header(conn, "location")
    %URI{query: query} = uri = URI.parse(location)
    {%{uri | query: nil} |> URI.to_string(), URI.decode_query(query || "")}
  end

  describe "discovery" do
    test "protected resource metadata names the resource and authorization server", %{conn: conn} do
      for path <- [
            "/.well-known/oauth-protected-resource/mcp",
            "/.well-known/oauth-protected-resource"
          ] do
        body = conn |> get(path) |> json_response(200)

        assert body["resource"] == SideboardMCP.resource_url()
        assert body["authorization_servers"] == [OAuth.issuer()]
        assert body["scopes_supported"] == Sideboard.Policy.oauth_scopes()
        assert body["bearer_methods_supported"] == ["header"]
        refute "offline_access" in body["scopes_supported"]
      end
    end

    test "the challenge's resource_metadata URL resolves", %{conn: conn} do
      path = URI.parse(SideboardMCP.resource_metadata_url()).path
      assert conn |> get(path) |> json_response(200)
    end

    test "authorization server metadata advertises what MCP clients check", %{conn: conn} do
      body = conn |> get("/.well-known/oauth-authorization-server") |> json_response(200)
      issuer = OAuth.issuer()

      assert body["issuer"] == issuer
      assert body["authorization_endpoint"] == issuer <> "/oauth/authorize"
      assert body["token_endpoint"] == issuer <> "/oauth/token"
      assert body["registration_endpoint"] == issuer <> "/oauth/register"
      assert body["revocation_endpoint"] == issuer <> "/oauth/revoke"
      assert body["code_challenge_methods_supported"] == ["S256"]
      assert body["token_endpoint_auth_methods_supported"] == ["none"]
      assert body["response_types_supported"] == ["code"]
      assert body["grant_types_supported"] == ["authorization_code", "refresh_token"]
      assert body["client_id_metadata_document_supported"] == true
      assert body["authorization_response_iss_parameter_supported"] == true
    end

    test "metadata and token endpoints allow cross-origin requests without cookies", %{conn: conn} do
      conn = get(conn, "/.well-known/oauth-authorization-server")
      assert get_resp_header(conn, "access-control-allow-origin") == ["*"]
      assert get_resp_header(conn, "set-cookie") == []

      preflight =
        build_conn()
        |> put_req_header("origin", "http://localhost:6274")
        |> options("/oauth/token")

      assert preflight.status == 204
      assert get_resp_header(preflight, "access-control-allow-origin") == ["*"]
      assert [methods] = get_resp_header(preflight, "access-control-allow-methods")
      assert methods =~ "POST"
    end
  end

  describe "GET /oauth/authorize" do
    setup do
      {verifier, challenge} = pkce_pair()
      %{verifier: verifier, challenge: challenge}
    end

    test "sends signed-out users to log in and back", %{conn: conn, challenge: challenge} do
      stub_cimd()
      path = "/oauth/authorize?" <> URI.encode_query(authorize_params(cimd_url(), challenge))
      conn = get(conn, path)

      assert redirected_to(conn) == ~p"/users/log-in"
      assert get_session(conn, :user_return_to) == path
    end

    test "shows the client's verified host and where the user will be sent", %{
      conn: conn,
      challenge: challenge
    } do
      stub_cimd(%{"client_name" => "<b>Example</b> Agent"})
      user = user_fixture()

      html =
        conn
        |> log_in_user(user)
        |> get(~p"/oauth/authorize?#{authorize_params(cimd_url(), challenge)}")
        |> html_response(200)

      assert html =~ "&lt;b&gt;Example&lt;/b&gt; Agent"
      assert html =~ ~s(<span class="font-mono font-semibold">client.example</span>)
      assert html =~ ~s(<span class="font-mono font-semibold">127.0.0.1</span>)
      assert html =~ ~s(id="loopback-warning")
      assert html =~ "artifacts:write"
    end

    test "flags self-registered clients as unverified", %{conn: conn, challenge: challenge} do
      client = dcr_client_fixture()

      html =
        conn
        |> log_in_user(user_fixture())
        |> get(~p"/oauth/authorize?#{authorize_params(client.client_id, challenge)}")
        |> html_response(200)

      assert html =~ ~s(id="client-unverified")
      refute html =~ ~s(id="client-host")
    end

    test "never redirects to an unregistered redirect URI", %{conn: conn, challenge: challenge} do
      stub_cimd()
      conn = log_in_user(conn, user_fixture())

      params =
        authorize_params(cimd_url(), challenge, %{"redirect_uri" => "https://evil.example/cb"})

      conn = get(conn, ~p"/oauth/authorize?#{params}")

      assert html_response(conn, 400) =~ "an address it hasn&#39;t registered"
      assert get_resp_header(conn, "location") == []
    end

    test "reports bad metadata documents on its own page", %{conn: conn, challenge: challenge} do
      stub_cimd(%{"client_id" => "https://someone-else.example/meta.json"})
      conn = log_in_user(conn, user_fixture())

      conn = get(conn, ~p"/oauth/authorize?#{authorize_params(cimd_url(), challenge)}")
      assert html_response(conn, 400) =~ "doesn&#39;t match"
    end

    test "a malformed state is an error, not a crash", %{conn: conn, challenge: challenge} do
      stub_cimd()
      params = authorize_params(cimd_url(), challenge, %{"state" => ["a", "b"]})

      {_base, query} =
        conn
        |> log_in_user(user_fixture())
        |> get(~p"/oauth/authorize?#{params}")
        |> location_params()

      assert query["error"] == "invalid_request"
      refute query["state"]
    end

    test "returns other errors to the client with state and iss", %{
      conn: conn,
      challenge: challenge
    } do
      stub_cimd()
      conn = log_in_user(conn, user_fixture())

      for {override, error} <- [
            {%{"code_challenge_method" => "plain"}, "invalid_request"},
            {%{"code_challenge" => ""}, "invalid_request"},
            {%{"resource" => "https://other.example/mcp"}, "invalid_target"},
            {%{"response_type" => "token"}, "unsupported_response_type"}
          ] do
        params = authorize_params(cimd_url(), challenge, override)
        {base, query} = conn |> get(~p"/oauth/authorize?#{params}") |> location_params()

        assert base == redirect_uri()
        assert query["error"] == error
        assert query["state"] == params["state"]
        assert query["iss"] == OAuth.issuer()
      end
    end
  end

  describe "full authorization code flow" do
    setup %{conn: conn} do
      stub_cimd()
      {verifier, challenge} = pkce_pair()
      user = user_fixture()
      org = org_fixture(user, %{name: "Acme"})

      %{
        conn: log_in_user(conn, user),
        user: user,
        org: org,
        verifier: verifier,
        params: authorize_params(cimd_url(), challenge)
      }
    end

    defp consent(conn, params, extra) do
      post(conn, ~p"/oauth/authorize", Map.merge(params, extra))
    end

    test "consent → code → tokens", %{conn: conn, org: org, verifier: verifier, params: params} do
      assert conn |> get(~p"/oauth/authorize?#{params}") |> html_response(200) =~ "Acme"

      {base, query} =
        conn
        |> consent(params, %{
          "decision" => "allow",
          "org_id" => to_string(org.id),
          "approved_scopes" => ["artifacts:read", "comments:write"]
        })
        |> location_params()

      assert base == redirect_uri()
      assert query["state"] == params["state"]
      assert query["iss"] == OAuth.issuer()
      assert "sb_ac_" <> _ = code = query["code"]

      token_conn =
        post(build_conn(), ~p"/oauth/token", %{
          "grant_type" => "authorization_code",
          "code" => code,
          "client_id" => cimd_url(),
          "redirect_uri" => redirect_uri(),
          "code_verifier" => verifier,
          "resource" => SideboardMCP.resource_url()
        })

      body = json_response(token_conn, 200)
      assert get_resp_header(token_conn, "cache-control") == ["no-store"]
      assert body["token_type"] == "Bearer"
      assert body["scope"] == "artifacts:read comments:write"

      assert {:ok, scope} = OAuth.authenticate_access_token(body["access_token"])
      assert scope.org.id == org.id
      assert scope.agent.name == "Example Agent"

      refreshed =
        build_conn()
        |> post(~p"/oauth/token", %{
          "grant_type" => "refresh_token",
          "refresh_token" => body["refresh_token"],
          "client_id" => cimd_url()
        })
        |> json_response(200)

      assert refreshed["refresh_token"] != body["refresh_token"]

      assert build_conn()
             |> post(~p"/oauth/token", %{
               "grant_type" => "refresh_token",
               "refresh_token" => body["refresh_token"],
               "client_id" => cimd_url()
             })
             |> json_response(400)
             |> Map.fetch!("error") == "invalid_grant"
    end

    test "denying sends access_denied back", %{conn: conn, params: params, org: org} do
      {_base, query} =
        conn
        |> consent(params, %{"decision" => "deny", "org_id" => to_string(org.id)})
        |> location_params()

      assert query["error"] == "access_denied"
      assert query["iss"] == OAuth.issuer()
      refute query["code"]
    end

    test "unchecking every scope grants nothing", %{conn: conn, params: params, org: org} do
      {_base, query} =
        conn
        |> consent(params, %{"decision" => "allow", "org_id" => to_string(org.id)})
        |> location_params()

      assert query["error"] == "access_denied"
    end

    test "the decision re-validates the request rather than trusting the form", %{
      conn: conn,
      params: params,
      org: org
    } do
      tampered = %{params | "redirect_uri" => "https://evil.example/cb"}

      conn =
        consent(conn, tampered, %{
          "decision" => "allow",
          "org_id" => to_string(org.id),
          "approved_scopes" => ["artifacts:read"]
        })

      assert conn.status == 400
      assert get_resp_header(conn, "location") == []
    end

    test "can't authorize for a workspace you aren't in", %{conn: conn, params: params} do
      other = org_fixture()

      conn =
        consent(conn, params, %{
          "decision" => "allow",
          "org_id" => to_string(other.id),
          "approved_scopes" => ["artifacts:read"]
        })

      assert html_response(conn, 403) =~ "not a member"
    end

    test "the consent form is CSRF-protected", %{user: user, params: params, org: org} do
      conn =
        build_conn()
        |> log_in_user(user)
        |> Plug.Conn.put_private(:plug_skip_csrf_protection, false)

      assert_raise Plug.CSRFProtection.InvalidCSRFTokenError, fn ->
        consent(conn, params, %{
          "decision" => "allow",
          "org_id" => to_string(org.id),
          "approved_scopes" => ["artifacts:read"]
        })
      end
    end
  end

  describe "POST /oauth/token" do
    test "errors are JSON with an error code", %{conn: conn} do
      body = conn |> post(~p"/oauth/token", %{"grant_type" => "password"}) |> json_response(400)
      assert body["error"] == "unsupported_grant_type"
      assert body["error_description"]
    end
  end

  describe "POST /oauth/register" do
    test "registers a public client", %{conn: conn} do
      body =
        conn
        |> post(~p"/oauth/register", %{
          "client_name" => "MCP Inspector",
          "redirect_uris" => ["http://localhost:6274/oauth/callback"]
        })
        |> json_response(201)

      assert "sb_dcr_" <> _ = body["client_id"]
      assert body["token_endpoint_auth_method"] == "none"
      refute Map.has_key?(body, "client_secret")
    end

    test "rejects invalid metadata", %{conn: conn} do
      body =
        conn
        |> post(~p"/oauth/register", %{"redirect_uris" => ["http://evil.example/cb"]})
        |> json_response(400)

      assert body["error"] == "invalid_redirect_uri"
    end
  end

  describe "POST /oauth/revoke" do
    test "always answers 200", %{conn: conn} do
      scope = org_scope_fixture()
      tokens = oauth_tokens_fixture(scope)

      conn =
        post(conn, ~p"/oauth/revoke", %{
          "token" => tokens.access_token,
          "client_id" => tokens.client.client_id
        })

      assert conn.status == 200
      assert OAuth.authenticate_access_token(tokens.access_token) == {:error, :invalid}

      assert post(build_conn(), ~p"/oauth/revoke", %{"token" => "sb_at_unknown"}).status == 200
    end
  end
end
