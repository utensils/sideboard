defmodule SideboardMCP.TransportTest do
  # Tool handlers run outside the test process; see SideboardMCP.TestClient.
  use SideboardWeb.ConnCase, async: false

  import Sideboard.AgentsFixtures
  import Sideboard.OrgsFixtures

  alias SideboardMCP.TestClient

  setup do
    scope = org_scope_fixture(:editor)
    %{scope: scope, token: api_token_fixture(scope)}
  end

  describe "authentication" do
    test "missing or bad tokens get a 401 challenge pointing at resource metadata" do
      for token <- [nil, "sb_pat_wrong", "garbage"] do
        conn = TestClient.request(token, "tools/list", %{})
        assert conn.status == 401
        [challenge] = get_resp_header(conn, "www-authenticate")

        assert challenge =~
                 ~s(Bearer resource_metadata="#{SideboardMCP.resource_metadata_url()}")

        if token, do: assert(challenge =~ ~s(error="invalid_token"))
      end
    end

    test "GET is challenged too", %{conn: conn} do
      assert get(conn, "/mcp").status == 401
    end

    test "the MCP endpoint sets no cookies", %{token: token} do
      conn = TestClient.request(token, "tools/list", %{})
      assert conn.status == 200
      assert get_resp_header(conn, "set-cookie") == []
    end
  end

  describe "origin check" do
    test "rejects foreign and opaque origins, allows the app and none", %{token: token} do
      for {origin, status} <- [
            {"https://evil.example", 403},
            {"null", 403},
            {SideboardWeb.UserContent.origin(), 403},
            {SideboardWeb.Endpoint.url(), 200}
          ] do
        conn =
          build_conn()
          |> put_req_header("origin", origin)
          |> put_req_header("authorization", "Bearer " <> token)
          |> put_req_header("accept", "application/json, text/event-stream")
          |> put_req_header("content-type", "application/json")
          |> put_req_header("mcp-protocol-version", "2026-07-28")
          |> put_req_header("mcp-method", "tools/list")
          |> post(
            "/mcp",
            Jason.encode!(%{
              jsonrpc: "2.0",
              id: 1,
              method: "tools/list",
              params: %{"_meta" => TestClient.meta()}
            })
          )

        assert conn.status == status, "origin #{origin}"
      end
    end
  end

  describe "protocol" do
    test "whoami over the stateless era", %{scope: scope, token: token} do
      assert {:ok, me} = TestClient.call(token, "whoami")
      assert me["user"]["id"] == scope.user.id
      assert me["org"]["slug"] == scope.org.slug
      assert me["role"] == "editor"
      assert me["agent"]["name"] =~ "Claude ("
      assert me["can"] == %{"read" => true, "write" => true, "comment" => true}
      assert me["client_info"]["name"] == "test-agent"
    end

    @tag :capture_log
    test "header and body must agree", %{token: token} do
      conn =
        TestClient.request(
          token,
          "tools/call",
          %{"name" => "whoami", "arguments" => %{}},
          "other"
        )

      assert conn.status == 400
      assert %{"error" => %{"code" => -32_020}} = Jason.decode!(conn.resp_body)
    end

    test "session-based clients (2025-11-25) still work", %{token: token} do
      post_rpc = fn conn, body ->
        conn
        |> put_req_header("authorization", "Bearer " <> token)
        |> put_req_header("accept", "application/json, text/event-stream")
        |> put_req_header("content-type", "application/json")
        |> post("/mcp", Jason.encode!(Map.put(body, :jsonrpc, "2.0")))
      end

      init =
        post_rpc.(build_conn(), %{
          id: 1,
          method: "initialize",
          params: %{
            protocolVersion: "2025-11-25",
            capabilities: %{},
            clientInfo: %{name: "legacy", version: "1"}
          }
        })

      assert %{"result" => %{"protocolVersion" => "2025-11-25"}} =
               TestClient.decode(init.resp_body)

      [session] = get_resp_header(init, "mcp-session-id")

      session_conn = fn ->
        build_conn()
        |> put_req_header("mcp-session-id", session)
        |> put_req_header("mcp-protocol-version", "2025-11-25")
      end

      post_rpc.(session_conn.(), %{method: "notifications/initialized"})

      call =
        post_rpc.(session_conn.(), %{
          id: 2,
          method: "tools/call",
          params: %{name: "whoami", arguments: %{}}
        })

      assert %{"result" => %{"structuredContent" => %{"role" => "editor"}}} =
               TestClient.decode(call.resp_body)
    end
  end
end
