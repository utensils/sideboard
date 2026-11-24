defmodule SideboardMCP.ArtifactToolsTest do
  use SideboardWeb.ConnCase, async: false

  import Sideboard.AgentsFixtures
  import Sideboard.LibraryFixtures
  import Sideboard.OrgsFixtures

  alias Sideboard.Library
  alias SideboardMCP.TestClient, as: MCP

  setup do
    scope = org_scope_fixture(:editor)
    %{scope: scope, token: api_token_fixture(scope)}
  end

  test "lists every tool with descriptions", %{token: token} do
    conn = MCP.request(token, "tools/list", %{})
    %{"result" => %{"tools" => tools}} = MCP.decode(conn.resp_body)
    names = Enum.map(tools, & &1["name"])

    for name <- ~w(whoami search_artifacts list_folders create_folder get_artifact create_artifact
                   edit_artifact replace_artifact update_artifact_metadata list_versions
                   restore_version list_comments add_comment reply_to_comment
                   resolve_comment get_design_guide get_theme) do
      assert name in names
    end

    assert Enum.all?(tools, &(String.length(&1["description"]) > 40))
  end

  test "create, read, edit, replace, restore", %{scope: scope, token: token} do
    {:ok, %{"folder" => folder}} = MCP.call(token, "create_folder", %{"name" => "Reports"})

    assert {:ok, %{"artifact" => created}} =
             MCP.call(token, "create_artifact", %{
               "title" => "Q3",
               "html" => "<p>Revenue up</p>",
               "folder_id" => folder["id"],
               "tags" => ["finance"],
               "change_summary" => "First cut"
             })

    assert created["version"] == 1
    assert created["tags"] == ["finance"]
    assert created["url"] =~ "/o/#{scope.org.slug}/a/#{created["slug"]}"

    {:ok, read} = MCP.call(token, "get_artifact", %{"artifact_id" => created["id"]})
    assert read["html"] == "<p>Revenue up</p>"
    assert read["showing_version"]["author"]["type"] == "agent"
    assert read["showing_version"]["author"]["name"] =~ "Claude ("
    assert read["open_comment_threads"] == 0
    assert {:ok, %{"id" => id}} = MCP.call(token, "get_artifact", %{"slug" => created["slug"]})
    assert id == created["id"]

    assert {:ok, %{"artifact" => %{"version" => 2}}} =
             MCP.call(token, "edit_artifact", %{
               "artifact_id" => id,
               "base_version" => 1,
               "edits" => [%{"old_string" => "up", "new_string" => "up 12%"}],
               "change_summary" => "Add number"
             })

    assert {:ok, %{"artifact" => %{"version" => 3}}} =
             MCP.call(token, "replace_artifact", %{
               "artifact_id" => id,
               "base_version" => 2,
               "html" => "<p>Rewritten</p>"
             })

    assert {:ok, %{"current_version" => 3, "versions" => [v3, v2, v1]}} =
             MCP.call(token, "list_versions", %{"artifact_id" => id})

    assert {v3["number"], v2["change_summary"], v1["number"]} == {3, "Add number", 1}

    assert {:ok, %{"artifact" => %{"version" => 4}}} =
             MCP.call(token, "restore_version", %{
               "artifact_id" => id,
               "version" => 2,
               "base_version" => 3
             })

    assert {:ok, %{"html" => "<p>Revenue up 12%</p>"}} =
             MCP.call(token, "get_artifact", %{"artifact_id" => id})

    assert {:ok, %{"html" => "<p>Revenue up</p>"}} =
             MCP.call(token, "get_artifact", %{"artifact_id" => id, "version" => 1})

    {:ok, %{"results" => [hit]}} = MCP.call(token, "search_artifacts", %{"query" => "12%"})
    assert hit["id"] == id

    {:ok, %{"folders" => [%{"path" => "Reports"}]}} = MCP.call(token, "list_folders")
  end

  test "search returns a continuation and preserves the page count", %{scope: scope, token: token} do
    for _ <- 1..3, do: artifact_fixture(scope)

    assert {:ok, %{"count" => 2, "total" => 3, "next_page" => 2, "results" => first}} =
             MCP.call(token, "search_artifacts", %{"limit" => 2})

    assert {:ok, %{"count" => 1, "next_page" => nil, "results" => [last]}} =
             MCP.call(token, "search_artifacts", %{"limit" => 2, "page" => 2})

    refute last["id"] in Enum.map(first, & &1["id"])
  end

  test "metadata updates", %{scope: scope, token: token} do
    folder = folder_fixture(scope, name: "Archive")
    artifact = artifact_fixture(scope, folder_id: folder.id, tags: ["old"])

    assert {:ok, %{"artifact" => updated}} =
             MCP.call(token, "update_artifact_metadata", %{
               "artifact_id" => artifact.id,
               "base_version" => 1,
               "title" => "Renamed",
               "tags" => ["new"]
             })

    assert {updated["title"], updated["tags"], updated["folder_id"]} ==
             {"Renamed", ["new"], folder.id}

    assert updated["metadata_revision"] == 2

    assert {:error, %{"error" => "metadata_conflict", "current_metadata_revision" => 2}} =
             MCP.call(token, "update_artifact_metadata", %{
               "artifact_id" => artifact.id,
               "base_version" => 1,
               "tags" => ["late"]
             })

    assert {:ok, %{"metadata_revision" => read_revision, "tags" => ["new"]}} =
             MCP.call(token, "get_artifact", %{"artifact_id" => artifact.id})

    assert {:ok, %{"artifact" => %{"folder_id" => nil, "version" => 1, "metadata_revision" => 3}}} =
             MCP.call(token, "update_artifact_metadata", %{
               "artifact_id" => artifact.id,
               "base_version" => 1,
               "base_metadata_revision" => read_revision,
               "folder_id" => 0
             })
  end

  test "conflicts and failed edits are explained", %{scope: scope, token: token} do
    artifact = artifact_fixture(scope, html: "<p>one</p>\n<p>two</p>")

    {:ok, _} =
      Library.create_version(scope, artifact.id, 1, %{
        html: "<p>uno</p>\n<p>two</p>",
        source: :web_code
      })

    assert {:error, conflict} =
             MCP.call(token, "edit_artifact", %{
               "artifact_id" => artifact.id,
               "base_version" => 1,
               "edits" => [%{"old_string" => "two", "new_string" => "2"}]
             })

    assert conflict["error"] == "version_conflict"
    assert conflict["current_version"] == 2
    assert conflict["diff_summary"] == "+1 −1 lines"
    assert [%{"number" => 2, "author" => %{"type" => "user"}}] = conflict["changes_since"]
    assert conflict["hint"] =~ "base_version 2"

    assert {:error, %{"error" => "edit_failed", "index" => 0, "matches" => 2}} =
             MCP.call(token, "edit_artifact", %{
               "artifact_id" => artifact.id,
               "base_version" => 2,
               "edits" => [%{"old_string" => "<p>", "new_string" => "<div>"}]
             })
  end

  @tag :capture_log
  test "bad arguments are protocol errors", %{token: token} do
    assert {:rpc_error, %{"code" => -32_602}} =
             MCP.call(token, "edit_artifact", %{"artifact_id" => "seven", "base_version" => 1})
  end

  test "permissions: read-only tokens, viewers and other orgs", %{scope: scope} do
    artifact = artifact_fixture(scope)
    read_only = api_token_fixture(scope, scopes: ["artifacts:read"])
    viewer = scope.org |> member_scope_fixture(:viewer) |> api_token_fixture()
    outsider = api_token_fixture(org_scope_fixture())

    assert {:error, %{"error" => "insufficient_scope", "required_scope" => "artifacts:write"}} =
             MCP.call(read_only, "create_artifact", %{"title" => "x", "html" => "x"})

    assert {:ok, _} = MCP.call(read_only, "get_artifact", %{"artifact_id" => artifact.id})

    assert {:error, %{"error" => "forbidden", "message" => message}} =
             MCP.call(viewer, "replace_artifact", %{
               "artifact_id" => artifact.id,
               "base_version" => 1,
               "html" => "x"
             })

    assert message =~ "viewer"

    for {tool, args} <- [
          {"get_artifact", %{"artifact_id" => artifact.id}},
          {"get_artifact", %{"slug" => artifact.slug}},
          {"list_versions", %{"artifact_id" => artifact.id}},
          {"edit_artifact",
           %{
             "artifact_id" => artifact.id,
             "base_version" => 1,
             "edits" => [%{"old_string" => "Hello", "new_string" => "x"}]
           }},
          {"restore_version",
           %{"artifact_id" => artifact.id, "version" => 1, "base_version" => 1}},
          {"update_artifact_metadata",
           %{"artifact_id" => artifact.id, "base_version" => 1, "title" => "x"}}
        ] do
      assert {:error, %{"error" => "not_found"}} = MCP.call(outsider, tool, args), tool
    end

    assert {:ok, %{"results" => []}} =
             MCP.call(outsider, "search_artifacts", %{"query" => "Hello"})

    assert {:ok, %{"count" => 1}} = MCP.call(read_only, "search_artifacts", %{"query" => "Hello"})
  end
end
