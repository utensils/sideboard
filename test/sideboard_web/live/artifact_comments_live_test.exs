defmodule SideboardWeb.ArtifactCommentsLiveTest do
  use SideboardWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Sideboard.LibraryFixtures
  import Sideboard.OrgsFixtures

  alias Sideboard.{Discussions, Library}

  setup %{conn: conn} do
    scope = org_scope_fixture(:viewer)
    artifact = artifact_fixture(org_admin(scope), html: "<p>Ship in May.</p>")
    %{scope: scope, artifact: artifact, conn: log_in_user(conn, scope.user)}
  end

  # Viewers can comment, so the logged-in person is a viewer; artifacts are
  # created by an editor in the same org.
  defp org_admin(scope), do: member_scope_fixture(scope.org, :editor)

  defp open(conn, scope, artifact) do
    {:ok, lv, _html} = live(conn, ~p"/o/#{scope.org.slug}/a/#{artifact.slug}")
    lv
  end

  test "comments on a selection and highlights it in the frame", %{conn: conn} = ctx do
    lv = open(conn, ctx.scope, ctx.artifact)

    lv
    |> element("#artifact-frame")
    |> render_hook("selection", %{anchor: %{quote: "in May", selector: "body > p:nth-of-type(1)"}})

    lv |> element("#comment-selection") |> render_click()
    assert has_element?(lv, "#comment-anchor", "in May")

    lv |> form("#comment-form", comment: %{body: "Is <May> realistic?"}) |> render_submit()

    assert [comment] = Discussions.list_comments(ctx.scope, ctx.artifact.id)
    assert comment.anchor_quote == "in May"
    assert comment.anchor_selector == "body > p:nth-of-type(1)"
    assert comment.anchor_version_number == 1
    assert has_element?(lv, "#comment-#{comment.id}", "Is <May> realistic?")
    refute render(lv) =~ "Is <May>"
    assert has_element?(lv, "#open-count", "1")

    assert_push_event(lv, "frame:highlight", %{anchors: [%{id: id, quote: "in May"}], active: id})
    assert id == comment.id

    # The frame reports which anchors it could still find.
    lv |> element("#artifact-frame") |> render_hook("anchors_found", %{found: []})
    assert has_element?(lv, "#detached-#{comment.id}")
    lv |> element("#artifact-frame") |> render_hook("anchors_found", %{found: ["#{comment.id}"]})
    refute has_element?(lv, "#detached-#{comment.id}")
  end

  test "replies, resolves and reopens", %{conn: conn} = ctx do
    {:ok, c} = Discussions.add_comment(ctx.scope, ctx.artifact.id, %{body: "First"})
    lv = open(conn, ctx.scope, ctx.artifact)
    lv |> element("#toggle-comments") |> render_click()

    lv |> element("#comment-#{c.id} button", "Reply") |> render_click()
    lv |> form("#reply-form-#{c.id}", reply: %{body: "Agreed"}) |> render_submit()
    assert has_element?(lv, "#comment-#{c.id}", "Agreed")

    lv |> element("#toggle-resolved-#{c.id}") |> render_click()
    assert has_element?(lv, "#comments-empty")
    refute has_element?(lv, "#open-count")

    lv |> element("#comments-resolved") |> render_click()
    assert has_element?(lv, "#comment-#{c.id}", "Resolved by")
    lv |> element("#toggle-resolved-#{c.id}") |> render_click()
    assert has_element?(lv, "#comments-empty")
  end

  test "comments from agents and others appear live", %{conn: conn} = ctx do
    lv = open(conn, ctx.scope, ctx.artifact)
    lv |> element("#toggle-comments") |> render_click()

    {:ok, c} =
      Discussions.add_comment(org_admin(ctx.scope), ctx.artifact.id, %{body: "From elsewhere"})

    assert has_element?(lv, "#comment-#{c.id}", "From elsewhere")
    assert has_element?(lv, "#open-count", "1")
  end

  test "selections are ignored while viewing an old version", %{conn: conn} = ctx do
    {:ok, _} =
      Library.create_version(org_admin(ctx.scope), ctx.artifact.id, 1, %{
        html: "<p>v2</p>",
        source: :mcp
      })

    lv = open(conn, ctx.scope, ctx.artifact)
    lv |> element("#toggle-history") |> render_click()
    lv |> element("#version-1 button", "v1") |> render_click()
    lv |> element("#artifact-frame") |> render_hook("selection", %{anchor: %{quote: "May"}})
    refute has_element?(lv, "#comment-selection")
  end

  test "shows who else is here and what they're doing", %{conn: conn} = ctx do
    lv = open(conn, ctx.scope, ctx.artifact)
    editor = org_admin(ctx.scope)
    other = conn |> recycle() |> log_in_user(editor.user) |> open(ctx.scope, ctx.artifact)

    eventually(fn -> has_element?(lv, "#present-user-#{editor.user.id}") end)
    assert has_element?(lv, "#present-user-#{ctx.scope.user.id}")

    other |> element("#edit-text") |> render_click()
    eventually(fn -> has_element?(lv, "#present-user-#{editor.user.id}[data-tip$='editing']") end)

    other |> element("#discard-edit") |> render_click()
    eventually(fn -> has_element?(lv, "#present-user-#{editor.user.id}[data-tip$='viewing']") end)
  end

  # Presence diffs arrive asynchronously from the tracker.
  defp eventually(check, tries \\ 50) do
    cond do
      check.() -> :ok
      tries == 0 -> flunk("condition never became true")
      true -> Process.sleep(20) && eventually(check, tries - 1)
    end
  end
end
