defmodule SideboardMCP.OAuthAccessTest do
  # Tool handlers run outside the test process; see SideboardMCP.TestClient.
  use SideboardWeb.ConnCase, async: false

  import Sideboard.AgentsFixtures
  import Sideboard.OAuthFixtures
  import Sideboard.OrgsFixtures

  alias Sideboard.{OAuth, Repo}
  alias Sideboard.OAuth.Token
  alias SideboardMCP.TestClient

  setup do
    %{scope: org_scope_fixture(:editor)}
  end

  test "an OAuth access token acts as the client's agent", %{scope: scope} do
    tokens = oauth_tokens_fixture(scope)

    assert {:ok, me} = TestClient.call(tokens.access_token, "whoami")
    assert me["agent"]["name"] =~ ~r/^Test Agent \(.+'s\)$/
    assert me["org"]["id"] == scope.org.id
    assert me["granted_scopes"] == Sideboard.Policy.oauth_scopes()
  end

  test "the 401 challenge suggests the scopes to request" do
    conn = TestClient.request(nil, "tools/list", %{})
    [challenge] = get_resp_header(conn, "www-authenticate")
    assert challenge =~ ~s(scope="artifacts:read artifacts:write comments:write")
  end

  test "a missing scope gets a 403 step-up challenge", %{scope: scope} do
    tokens = oauth_tokens_fixture(scope, scopes: ["artifacts:read"])

    conn =
      TestClient.request(
        tokens.access_token,
        "tools/call",
        %{"name" => "create_artifact", "arguments" => %{"title" => "x", "html" => "<p>x</p>"}},
        "create_artifact"
      )

    assert conn.status == 403
    [challenge] = get_resp_header(conn, "www-authenticate")
    assert challenge =~ ~s(Bearer error="insufficient_scope")
    assert challenge =~ ~s(scope="artifacts:write")
    assert challenge =~ ~s(resource_metadata="#{SideboardMCP.resource_metadata_url()}")

    assert {:ok, _} = TestClient.call(tokens.access_token, "search_artifacts", %{"query" => ""})
  end

  test "role limits stay tool errors, since re-authorizing can't fix them" do
    viewer = org_scope_fixture(:viewer)
    tokens = oauth_tokens_fixture(viewer)

    assert {:error, %{"error" => "forbidden"}} =
             TestClient.call(tokens.access_token, "create_artifact", %{
               "title" => "x",
               "html" => "<p>x</p>"
             })
  end

  test "personal API tokens keep the tool-level scope error", %{scope: scope} do
    token = api_token_fixture(scope, scopes: ["artifacts:read"])

    assert {:error, %{"error" => "insufficient_scope", "required_scope" => "artifacts:write"}} =
             TestClient.call(token, "create_artifact", %{"title" => "x", "html" => "<p>x</p>"})
  end

  test "tokens for another resource, expired or revoked tokens get 401", %{scope: scope} do
    tokens = oauth_tokens_fixture(scope)
    assert TestClient.request(tokens.access_token, "tools/list", %{}).status == 200

    Repo.update_all(Token, set: [resource: "https://other.example/mcp"])
    conn = TestClient.request(tokens.access_token, "tools/list", %{})
    assert conn.status == 401
    assert [challenge] = get_resp_header(conn, "www-authenticate")
    assert challenge =~ ~s(error="invalid_token")

    fresh = oauth_tokens_fixture(scope, client: tokens.client)
    [grant] = OAuth.list_grants(scope)
    {:ok, _} = OAuth.revoke_grant(scope, grant.id)
    assert TestClient.request(fresh.access_token, "tools/list", %{}).status == 401

    assert TestClient.request(fresh.refresh_token, "tools/list", %{}).status == 401
  end

  test "every tool declares the policy action it needs" do
    for tool <- SideboardMCP.Server.__components__(:tool) do
      assert SideboardMCP.tool_action(tool.name) in [nil, :read, :write, :comment], tool.name
    end

    assert SideboardMCP.tool_action("whoami") == nil
    assert SideboardMCP.tool_action("edit_artifact") == :write
    assert SideboardMCP.tool_action("nope") == :unknown
  end
end
