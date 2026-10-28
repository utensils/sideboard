defmodule SideboardMCP.EndToEndTest do
  @moduledoc """
  Two agents working for two people on one artifact, through /mcp only:
  agent A creates it, agent B edits it, A's stale edit conflicts, A re-reads
  and retries, B comments and A resolves the thread.
  """
  use SideboardWeb.ConnCase, async: false

  import Sideboard.AgentsFixtures
  import Sideboard.OrgsFixtures

  alias SideboardMCP.TestClient, as: MCP

  test "two agents collaborate on one artifact" do
    sean = org_scope_fixture(:owner)
    priya = member_scope_fixture(sean.org, :editor)
    claude = api_token_fixture(sean, name: "Claude")
    codex = api_token_fixture(priya, name: "Codex")

    # Agent A reads the guide and creates the artifact.
    {:ok, %{"markdown" => _}} = MCP.call(claude, "get_design_guide")

    {:ok, %{"artifact" => created}} =
      MCP.call(claude, "create_artifact", %{
        "title" => "Launch plan",
        "html" => "<h1>Launch plan</h1>\n<p>Ship on May 1.</p>\n<p>Owner: TBD</p>\n",
        "tags" => ["launch"],
        "change_summary" => "First draft"
      })

    id = created["id"]
    assert created["version"] == 1

    # Agent B finds it, reads it and edits on version 1.
    {:ok, %{"results" => [%{"id" => ^id}]}} =
      MCP.call(codex, "search_artifacts", %{"query" => "launch"})

    {:ok, %{"version" => 1, "html" => html}} =
      MCP.call(codex, "get_artifact", %{"artifact_id" => id})

    assert html =~ "Owner: TBD"

    {:ok, %{"artifact" => %{"version" => 2}}} =
      MCP.call(codex, "edit_artifact", %{
        "artifact_id" => id,
        "base_version" => 1,
        "edits" => [%{"old_string" => "Owner: TBD", "new_string" => "Owner: Priya"}],
        "change_summary" => "Assign owner"
      })

    # Agent A, still on version 1, conflicts and is told what changed.
    {:error, conflict} =
      MCP.call(claude, "edit_artifact", %{
        "artifact_id" => id,
        "base_version" => 1,
        "edits" => [%{"old_string" => "May 1", "new_string" => "May 8"}],
        "change_summary" => "Slip a week"
      })

    assert conflict["error"] == "version_conflict"
    assert conflict["base_version"] == 1
    assert conflict["current_version"] == 2
    assert conflict["diff_summary"] == "+1 −1 lines"

    assert [%{"number" => 2, "change_summary" => "Assign owner", "author" => author}] =
             conflict["changes_since"]

    assert author["type"] == "agent"
    assert author["name"] =~ ~r/^Codex \(.+'s\)$/

    # Nothing of A's was saved; A re-reads and retries on version 2.
    {:ok, %{"version" => 2, "html" => html}} =
      MCP.call(claude, "get_artifact", %{"artifact_id" => id})

    assert html =~ "May 1"

    {:ok, %{"artifact" => %{"version" => 3}}} =
      MCP.call(claude, "edit_artifact", %{
        "artifact_id" => id,
        "base_version" => 2,
        "edits" => [%{"old_string" => "May 1", "new_string" => "May 8"}],
        "change_summary" => "Slip a week"
      })

    {:ok, %{"html" => html}} = MCP.call(codex, "get_artifact", %{"artifact_id" => id})
    assert html == "<h1>Launch plan</h1>\n<p>Ship on May 8.</p>\n<p>Owner: Priya</p>\n"

    # Agent B comments on the date; agent A replies and resolves it.
    {:ok, %{"comment" => comment}} =
      MCP.call(codex, "add_comment", %{
        "artifact_id" => id,
        "body" => "Is May 8 confirmed with marketing?",
        "anchor_selector" => "p:nth-of-type(1)",
        "anchor_quote" => "Ship on May 8."
      })

    {:ok, %{"open_comment_threads" => 1}} =
      MCP.call(claude, "get_artifact", %{"artifact_id" => id})

    {:ok, %{"threads" => [%{"id" => thread_id}]}} =
      MCP.call(claude, "list_comments", %{"artifact_id" => id})

    assert thread_id == comment["id"]

    {:ok, _} =
      MCP.call(claude, "reply_to_comment", %{
        "comment_id" => thread_id,
        "body" => "Yes, confirmed."
      })

    {:ok, _} = MCP.call(claude, "resolve_comment", %{"comment_id" => thread_id})

    {:ok, %{"threads" => [resolved]}} =
      MCP.call(codex, "list_comments", %{"artifact_id" => id, "status" => "resolved"})

    assert resolved["status"] == "resolved"
    assert resolved["resolved_by"]["name"] =~ ~r/^Claude \(.+'s\)$/
    assert [%{"body" => "Yes, confirmed."}] = resolved["replies"]

    # The history shows who did what.
    {:ok, %{"versions" => versions}} = MCP.call(codex, "list_versions", %{"artifact_id" => id})

    assert Enum.map(versions, &{&1["number"], &1["author"]["name"] |> String.split(" ") |> hd()}) ==
             [{3, "Claude"}, {2, "Codex"}, {1, "Claude"}]
  end
end
