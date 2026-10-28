defmodule SideboardMCP.AgentPresenceTest do
  use SideboardWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Sideboard.AgentsFixtures
  import Sideboard.LibraryFixtures
  import Sideboard.OrgsFixtures

  alias SideboardMCP.TestClient, as: MCP
  alias SideboardWeb.Presence

  setup do
    scope = org_scope_fixture(:editor)
    artifact = artifact_fixture(scope, html: "<p>Hello</p>")
    %{scope: scope, artifact: artifact, token: api_token_fixture(scope, name: "Claude")}
  end

  # The presence server works asynchronously (a cast, then the tracker).
  defp eventually(check, tries \\ 50) do
    cond do
      check.() -> :ok
      tries == 0 -> flunk("condition never became true")
      true -> Process.sleep(20) && eventually(check, tries - 1)
    end
  end

  defp agent_action(artifact_id) do
    artifact_id
    |> Presence.list_present()
    |> Enum.find_value(fn p -> p.kind == :agent && {p.name, p.action} end)
  end

  test "agents appear while they read and edit, and leave after the timeout", ctx do
    {:ok, %{"version" => 1}} =
      MCP.call(ctx.token, "get_artifact", %{"artifact_id" => ctx.artifact.id})

    eventually(fn -> match?({"Claude (" <> _, :reading}, agent_action(ctx.artifact.id)) end)

    {:ok, _} =
      MCP.call(ctx.token, "edit_artifact", %{
        "artifact_id" => ctx.artifact.id,
        "base_version" => 1,
        "edits" => [%{"old_string" => "Hello", "new_string" => "Hi"}]
      })

    eventually(fn -> match?({_, :editing}, agent_action(ctx.artifact.id)) end)

    [%{key: "agent:" <> agent_id}] =
      ctx.artifact.id |> Presence.list_present() |> Enum.filter(&(&1.kind == :agent))

    send(Sideboard.AgentPresence, {:expire, {ctx.artifact.id, String.to_integer(agent_id)}})
    eventually(fn -> agent_action(ctx.artifact.id) == nil end)
  end

  test "people see the agent on the artifact page", %{conn: conn} = ctx do
    {:ok, lv, _html} =
      conn
      |> log_in_user(ctx.scope.user)
      |> live(~p"/o/#{ctx.scope.org.slug}/a/#{ctx.artifact.slug}")

    {:ok, _} = MCP.call(ctx.token, "list_comments", %{"artifact_id" => ctx.artifact.id})
    eventually(fn -> has_element?(lv, "[id^='present-agent-'][data-tip$='reading']") end)
  end

  test "failed calls and other orgs' artifacts don't register", ctx do
    other = artifact_fixture(org_scope_fixture())

    {:error, %{"error" => "not_found"}} =
      MCP.call(ctx.token, "get_artifact", %{"artifact_id" => other.id})

    Process.sleep(50)
    assert Presence.list_present(other.id) == []
  end
end
