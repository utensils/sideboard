defmodule SideboardWeb.TokenLiveTest do
  use SideboardWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Sideboard.AgentsFixtures
  import Sideboard.OrgsFixtures

  alias Sideboard.Agents

  setup %{conn: conn} do
    scope = org_scope_fixture(:viewer)
    %{scope: scope, conn: log_in_user(conn, scope.user)}
  end

  test "creates a token, shows it once and lists it", %{conn: conn, scope: scope} do
    {:ok, lv, _html} = live(conn, ~p"/o/#{scope.org.slug}/tokens")
    assert has_element?(lv, "#no-tokens")

    html =
      lv
      |> form("#token-form",
        api_token: %{name: "Claude", scopes: ["artifacts:read"], expires_in: "30"}
      )
      |> render_submit()

    [raw] = Regex.run(~r/sb_pat_[A-Za-z0-9_-]+/, html)
    assert has_element?(lv, "#new-token", "claude mcp add --transport http sideboard")

    lv |> element("#new-token-connect-tab-codex") |> render_click()
    assert has_element?(lv, "#new-token-connect-command", ~s(export SIDEBOARD_TOKEN="#{raw}"))

    assert has_element?(
             lv,
             "#new-token-connect-command",
             "--bearer-token-env-var SIDEBOARD_TOKEN"
           )

    lv |> element("#new-token-connect-tab-antigravity") |> render_click()

    assert has_element?(
             lv,
             "#new-token-connect-command",
             ~s(agy mcp add --header "Authorization: Bearer #{raw}" sideboard)
           )

    assert has_element?(lv, "#new-token-connect-config", ~s("Authorization": "Bearer #{raw}"))

    assert {:ok, agent_scope} = Agents.authenticate_api_token(raw)
    assert agent_scope.grants == ["artifacts:read"]
    assert agent_scope.role == :viewer

    [token] = Agents.list_api_tokens(scope)
    assert DateTime.diff(token.expires_at, DateTime.utc_now(), :day) in 29..30
    assert has_element?(lv, "#token-#{token.id}", "Claude")

    # The raw token is not shown again after a reload.
    {:ok, _lv, html} = live(conn, ~p"/o/#{scope.org.slug}/tokens")
    refute html =~ raw
  end

  test "validates the form", %{conn: conn, scope: scope} do
    {:ok, lv, _html} = live(conn, ~p"/o/#{scope.org.slug}/tokens")

    html =
      lv
      |> form("#token-form", api_token: %{name: "", scopes: []})
      |> render_submit()

    assert html =~ "can&#39;t be blank"
    assert html =~ "pick at least one scope"
    assert Agents.list_api_tokens(scope) == []
  end

  test "revokes a token", %{conn: conn, scope: scope} do
    raw = api_token_fixture(scope)
    [token] = Agents.list_api_tokens(scope)
    {:ok, lv, _html} = live(conn, ~p"/o/#{scope.org.slug}/tokens")

    lv |> element("#token-#{token.id} button", "Revoke") |> render_click()
    refute has_element?(lv, "#token-#{token.id}")
    assert {:error, :invalid} = Agents.authenticate_api_token(raw)
  end

  test "only shows your own tokens in this workspace", %{conn: conn, scope: scope} do
    teammate = member_scope_fixture(scope.org, :editor)
    api_token_fixture(teammate, name: "Teammate token")
    {:ok, _lv, html} = live(conn, ~p"/o/#{scope.org.slug}/tokens")
    refute html =~ "Teammate token"
  end
end
