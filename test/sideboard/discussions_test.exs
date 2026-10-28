defmodule Sideboard.DiscussionsTest do
  use Sideboard.DataCase, async: true

  import Sideboard.AgentsFixtures
  import Sideboard.LibraryFixtures
  import Sideboard.OrgsFixtures
  import Sideboard.Tenancy

  alias Sideboard.{Agents, Discussions, Library}

  setup do
    scope = org_scope_fixture(:editor)
    %{scope: scope, artifact: artifact_fixture(scope)}
  end

  test "threads with anchors, replies and resolution", %{scope: scope, artifact: artifact} do
    viewer = member_scope_fixture(scope.org, :viewer)

    assert {:ok, comment} =
             Discussions.add_comment(viewer, artifact.id, %{
               body: "  Is this number right?  ",
               anchor_selector: "#revenue",
               anchor_quote: "$4.2M"
             })

    assert comment.body == "Is this number right?"
    assert comment.status == :open
    assert comment.anchor_version_number == 1
    assert comment.author_user_id == viewer.user.id

    {:ok, reply} = Discussions.reply_to_comment(scope, comment.id, %{body: "Yes"})
    {:ok, nested} = Discussions.reply_to_comment(viewer, reply.id, %{body: "Thanks"})
    assert reply.parent_id == comment.id
    assert nested.parent_id == comment.id

    {:ok, agent_scope} = scope |> api_token_fixture() |> Agents.authenticate_api_token()
    assert {:ok, resolved} = Discussions.resolve_comment(agent_scope, reply.id)
    assert resolved.id == comment.id
    assert resolved.status == :resolved
    assert resolved.resolved_by_user_id == scope.user.id
    assert Agents.label(resolved.resolved_by_agent) =~ "Claude ("

    assert [] = Discussions.list_comments(scope, artifact.id, status: :open)
    assert [thread] = Discussions.list_comments(scope, artifact.id, status: :resolved)
    assert Enum.map(thread.replies, & &1.body) == ["Yes", "Thanks"]

    assert {:ok, %{status: :open, resolved_by_agent_id: nil}} =
             Discussions.reopen_comment(scope, comment.id)
  end

  test "validates bodies", %{scope: scope, artifact: artifact} do
    assert {:error, changeset} = Discussions.add_comment(scope, artifact.id, %{body: "  "})
    assert "can't be blank" in errors_on(changeset).body
  end

  test "comment events reach artifact subscribers", %{scope: scope, artifact: artifact} do
    :ok = Library.subscribe_artifact(scope, artifact.id)
    {:ok, comment} = Discussions.add_comment(scope, artifact.id, %{body: "hi"})
    assert_receive {:comment, %{event: :created, comment_id: id}}
    assert id == comment.id
  end

  test "read-only tokens can't comment", %{scope: scope, artifact: artifact} do
    {:ok, read_only} =
      scope |> api_token_fixture(scopes: ["artifacts:read"]) |> Agents.authenticate_api_token()

    assert {:error, :insufficient_scope} =
             Discussions.add_comment(read_only, artifact.id, %{body: "x"})
  end

  test "another org can't see or touch comments", %{scope: scope, artifact: artifact} do
    {:ok, comment} = Discussions.add_comment(scope, artifact.id, %{body: "secret"})
    other = org_scope_fixture()

    for fun <- [
          fn -> Discussions.list_comments(other, artifact.id) end,
          fn -> Discussions.get_comment(other, comment.id) end,
          fn -> Discussions.add_comment(other, artifact.id, %{body: "x"}) end,
          fn -> Discussions.reply_to_comment(other, comment.id, %{body: "x"}) end,
          fn -> Discussions.resolve_comment(other, comment.id) end,
          fn -> Discussions.reopen_comment(other, comment.id) end
        ] do
      assert_cross_org_denied(fun)
    end
  end
end
