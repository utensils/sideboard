defmodule SideboardMCP.CommentAndGuideToolsTest do
  use SideboardWeb.ConnCase, async: false

  import Sideboard.AgentsFixtures
  import Sideboard.LibraryFixtures
  import Sideboard.OrgsFixtures

  alias SideboardMCP.TestClient, as: MCP

  setup do
    scope = org_scope_fixture(:editor)
    %{scope: scope, token: api_token_fixture(scope), artifact: artifact_fixture(scope)}
  end

  test "comment threads", %{scope: scope, token: token, artifact: artifact} do
    viewer = scope.org |> member_scope_fixture(:viewer) |> api_token_fixture(name: "Codex")

    assert {:ok, %{"comment" => comment}} =
             MCP.call(viewer, "add_comment", %{
               "artifact_id" => artifact.id,
               "body" => "Typo here",
               "anchor_selector" => "p",
               "anchor_quote" => "Hello"
             })

    assert comment["status"] == "open"
    assert comment["anchor"] == %{"selector" => "p", "quote" => "Hello", "version" => 1}
    assert comment["author"]["name"] =~ "Codex ("
    assert comment["resolved_by"] == nil

    assert {:ok, %{"reply" => %{"body" => "Fixed"}}} =
             MCP.call(token, "reply_to_comment", %{
               "comment_id" => comment["id"],
               "body" => "Fixed"
             })

    assert {:ok, %{"thread" => %{"status" => "resolved", "resolved_by" => by}}} =
             MCP.call(token, "resolve_comment", %{"comment_id" => comment["id"]})

    assert by["name"] =~ "Claude ("

    assert {:ok, %{"count" => 0}} =
             MCP.call(token, "list_comments", %{"artifact_id" => artifact.id})

    assert {:ok, %{"threads" => [thread]}} =
             MCP.call(token, "list_comments", %{"artifact_id" => artifact.id, "status" => "all"})

    assert [%{"body" => "Fixed"}] = thread["replies"]

    no_comments = api_token_fixture(scope, scopes: ["artifacts:read", "artifacts:write"])

    assert {:error, %{"error" => "insufficient_scope", "required_scope" => "comments:write"}} =
             MCP.call(no_comments, "add_comment", %{"artifact_id" => artifact.id, "body" => "x"})

    outsider = api_token_fixture(org_scope_fixture())

    for {tool, args} <- [
          {"list_comments", %{"artifact_id" => artifact.id}},
          {"add_comment", %{"artifact_id" => artifact.id, "body" => "x"}},
          {"reply_to_comment", %{"comment_id" => comment["id"], "body" => "x"}},
          {"resolve_comment", %{"comment_id" => comment["id"]}}
        ] do
      assert {:error, %{"error" => "not_found"}} = MCP.call(outsider, tool, args), tool
    end
  end

  test "design guide as tool, resource and prompt", %{token: token} do
    assert {:ok, %{"markdown" => "# Sideboard design guide" <> _}} =
             MCP.call(token, "get_design_guide")

    conn =
      MCP.request(
        token,
        "resources/read",
        %{"uri" => "sideboard://design-guide"},
        "sideboard://design-guide"
      )

    assert %{"result" => %{"contents" => [%{"text" => "# Sideboard design guide" <> _}]}} =
             MCP.decode(conn.resp_body)

    conn = MCP.request(token, "prompts/get", %{"name" => "design_guide"}, "design_guide")

    assert %{"result" => %{"messages" => [%{"content" => %{"text" => text}}]}} =
             MCP.decode(conn.resp_body)

    assert text =~ "Sideboard design guide"
  end

  test "theme tokens match the design guide", %{scope: scope, token: token} do
    assert {:ok, theme} = MCP.call(token, "get_theme")
    assert theme["cdn_allowlist"] == scope.org.cdn_allowlist
    assert theme["css"] =~ "@media (prefers-color-scheme: dark)"

    guide = SideboardMCP.DesignGuide.markdown()
    tokens = Map.keys(theme["tokens"]["shared"]) ++ Map.keys(theme["tokens"]["light"])

    for name <- Regex.scan(~r/--sb-[a-z0-9-]+/, guide) |> List.flatten() |> Enum.uniq() do
      assert Enum.any?(tokens, &String.starts_with?(&1, name)), "guide mentions unknown #{name}"
    end
  end
end
