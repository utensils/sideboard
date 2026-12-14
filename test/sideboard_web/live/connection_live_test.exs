defmodule SideboardWeb.ConnectionLiveTest do
  use SideboardWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Sideboard.OAuthFixtures
  import Sideboard.OrgsFixtures

  alias Sideboard.OAuth

  setup %{conn: conn} do
    scope = org_scope_fixture(:viewer)
    %{scope: scope, conn: log_in_user(conn, scope.user)}
  end

  test "switches setup instructions between Claude Code, Codex and Antigravity", %{
    conn: conn,
    scope: scope
  } do
    {:ok, lv, _html} = live(conn, ~p"/o/#{scope.org.slug}/connections")

    assert has_element?(
             lv,
             "#connect-agent-command",
             "claude mcp add --transport http sideboard"
           )

    lv |> element("#connect-agent-tab-codex") |> render_click()
    assert has_element?(lv, "#connect-agent-command", "codex mcp add sideboard --url")
    assert has_element?(lv, "#connect-agent-panel", "codex mcp login sideboard")

    lv |> element("#connect-agent-tab-antigravity") |> render_click()
    assert has_element?(lv, "#connect-agent-command", "agy mcp add sideboard")
    assert has_element?(lv, "#connect-agent-config", ~s("serverUrl"))

    lv |> element("#connect-agent-tab-claude") |> render_click()

    assert has_element?(
             lv,
             "#connect-agent-command",
             "claude mcp add --transport http sideboard"
           )
  end

  test "lists connected agents and disconnects them", %{conn: conn, scope: scope} do
    {:ok, lv, _html} = live(conn, ~p"/o/#{scope.org.slug}/connections")
    assert has_element?(lv, "#no-grants")

    tokens = oauth_tokens_fixture(scope, scopes: ["artifacts:read"])
    [grant] = OAuth.list_grants(scope)

    {:ok, lv, _html} = live(conn, ~p"/o/#{scope.org.slug}/connections")
    assert has_element?(lv, "#grant-#{grant.id}", "Test Agent")
    assert has_element?(lv, "#grant-#{grant.id}", "self-registered")
    assert has_element?(lv, "#grant-#{grant.id}", "artifacts:read")

    lv |> element("#grant-#{grant.id} button", "Disconnect") |> render_click()
    assert has_element?(lv, "#no-grants")
    assert OAuth.authenticate_access_token(tokens.access_token) == {:error, :invalid}
  end

  test "can't disconnect another member's agent", %{conn: conn, scope: scope} do
    colleague = member_scope_fixture(scope.org, :editor)
    oauth_tokens_fixture(colleague)
    [grant] = OAuth.list_grants(colleague)

    {:ok, lv, _html} = live(conn, ~p"/o/#{scope.org.slug}/connections")
    refute has_element?(lv, "#grant-#{grant.id}")
    assert render_click(lv, "revoke", %{"id" => grant.id}) =~ "doesn&#39;t exist"
    assert [_] = OAuth.list_grants(colleague)
  end
end
