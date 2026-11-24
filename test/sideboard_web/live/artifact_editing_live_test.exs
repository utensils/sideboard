defmodule SideboardWeb.ArtifactEditingLiveTest do
  use SideboardWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Sideboard.LibraryFixtures
  import Sideboard.OrgsFixtures

  alias Sideboard.Library
  alias Sideboard.Library.Draft
  alias Sideboard.Repo
  alias SideboardWeb.UserContent

  setup %{conn: conn} do
    scope = org_scope_fixture(:editor)
    artifact = artifact_fixture(scope, html: "<h1>Plan</h1>\n<p>Ship in May.</p>\n")
    %{scope: scope, artifact: artifact, conn: log_in_user(conn, scope.user)}
  end

  defp open(conn, scope, artifact) do
    {:ok, lv, _html} = live(conn, ~p"/o/#{scope.org.slug}/a/#{artifact.slug}")
    lv
  end

  defp frame_token(lv) do
    [src] =
      lv
      |> render()
      |> Floki.parse_document!()
      |> Floki.attribute("#artifact-frame iframe", "src")

    "/a/" <> token = URI.parse(src).path
    {:ok, payload} = UserContent.verify_token(token)
    payload
  end

  describe "text mode" do
    test "edits the document and saves a version after review", %{conn: conn} = ctx do
      lv = open(conn, ctx.scope, ctx.artifact)
      lv |> element("#edit-text") |> render_click()

      assert {_, _, version_id, {:edit, secret}} = frame_token(lv)
      assert version_id == ctx.artifact.current_version_id
      assert has_element?(lv, "#artifact-frame[data-secret='#{secret}']")
      assert has_element?(lv, "#save-edit[disabled]")

      lv |> element("#artifact-frame") |> render_hook("text_dirty", %{})
      lv |> element("#save-edit") |> render_click()
      assert_push_event(lv, "frame:serialize", %{})

      edited = "<h1>Plan</h1>\n<p>Ship in June.</p>\n"
      lv |> element("#artifact-frame") |> render_hook("text_html", %{html: edited})
      assert has_element?(lv, "#review-diff tr[data-op='ins']", "Ship in June.")
      assert has_element?(lv, "#review-diff tr[data-op='del']", "Ship in May.")

      lv |> form("#review-form", review: %{change_summary: "Slip"}) |> render_submit()

      assert {:ok, %{number: 2, html: ^edited, source: :web_text, change_summary: "Slip"}} =
               Library.get_version(ctx.scope, ctx.artifact.id)

      assert has_element?(lv, "#artifact-version", "v2")
      refute has_element?(lv, "#editing-badge")
      assert {_, _, _, :view} = frame_token(lv)
    end

    test "keeps the author's doctype spelling", %{conn: conn} = ctx do
      artifact = artifact_fixture(ctx.scope, html: "<!doctype html>\n<p>One</p>")
      lv = open(conn, ctx.scope, artifact)
      lv |> element("#edit-text") |> render_click()
      lv |> element("#artifact-frame") |> render_hook("text_dirty", %{})
      lv |> element("#save-edit") |> render_click()

      lv
      |> element("#artifact-frame")
      |> render_hook("text_html", %{html: "<!DOCTYPE html>\n<p>Two</p>"})

      lv |> form("#review-form") |> render_submit()

      assert {:ok, %{html: "<!doctype html>\n<p>Two</p>"}} =
               Library.get_version(ctx.scope, artifact.id)
    end

    test "viewers can't edit", %{conn: conn} = ctx do
      viewer = member_scope_fixture(ctx.scope.org, :viewer)
      lv = conn |> log_in_user(viewer.user) |> open(ctx.scope, ctx.artifact)

      refute has_element?(lv, "#edit-text")
      render_click(lv, "edit", %{"mode" => "text"})
      refute has_element?(lv, "#editing-badge")
    end
  end

  describe "code mode" do
    test "previews drafts from the usercontent origin and saves", %{conn: conn} = ctx do
      lv = open(conn, ctx.scope, ctx.artifact)
      lv |> element("#edit-code") |> render_click()

      editor = element(lv, "[phx-hook='CodeEditor']")
      render_hook(editor, "code_init", %{})
      assert_reply(lv, %{html: "<h1>Plan</h1>\n<p>Ship in May.</p>\n", theirs: nil})

      draft = "<h1>Plan</h1>\n<p>Ship in July.</p>\n"
      render_hook(editor, "code_changed", %{html: draft})

      assert {org_id, artifact_id, draft_id, :preview} = frame_token(lv)

      assert {%Draft{html: ^draft}, _org} =
               Library.get_draft_by_capability(org_id, artifact_id, draft_id)

      lv |> element("#save-edit") |> render_click()
      assert_push_event(lv, "code:collect", %{})
      render_hook(editor, "code_submit", %{html: draft})
      lv |> form("#review-form") |> render_submit()

      assert {:ok, %{number: 2, html: ^draft, source: :web_code, change_summary: nil}} =
               Library.get_version(ctx.scope, ctx.artifact.id)

      refute Repo.get(Draft, draft_id)
    end
  end

  describe "draft recovery" do
    test "restores an abandoned editor at its original base after another publication", ctx do
      {:ok, saved} =
        Library.put_draft(ctx.scope, ctx.artifact.id, "<p>Mine</p>", Ecto.UUID.generate(), 1)

      {:ok, _} =
        Library.create_version(ctx.scope, ctx.artifact.id, 1, %{
          html: "<p>Theirs</p>",
          source: :mcp
        })

      lv = open(ctx.conn, ctx.scope, ctx.artifact)
      lv |> element("#edit-code") |> render_click()
      assert has_element?(lv, "#saved-drafts", "From v1")
      timestamp = DateTime.to_iso8601(saved.updated_at)
      assert has_element?(lv, "#saved-drafts time[datetime='#{timestamp}']")

      lv |> element("#resume-draft-#{saved.id}") |> render_click()
      assert has_element?(lv, "#editing-badge", "from v1")
      assert has_element?(lv, "#conflict-alert", "v1 → v2")
      refute Repo.get(Draft, saved.id)

      editor = element(lv, "[phx-hook='CodeEditor']")
      render_hook(editor, "code_init", %{})
      assert_reply(lv, %{html: "<p>Mine</p>", theirs: nil})

      lv |> element("#conflict-merge") |> render_click()
      render_hook(editor, "code_submit", %{html: "<p>Mine</p>"})
      assert has_element?(lv, "#editing-badge", "from v2")
      element(lv, "[phx-hook='CodeEditor']") |> render_hook("code_init", %{})
      assert_reply(lv, %{html: "<p>Mine</p>", theirs: "<p>Theirs</p>"})
    end

    test "a resumed side-by-side edit keeps its comparison document", ctx do
      {:ok, saved} =
        Library.put_draft(
          ctx.scope,
          ctx.artifact.id,
          "<p>Partially merged</p>",
          Ecto.UUID.generate(),
          1,
          true
        )

      lv = open(ctx.conn, ctx.scope, ctx.artifact)
      lv |> element("#edit-code") |> render_click()
      lv |> element("#resume-draft-#{saved.id}") |> render_click()
      element(lv, "[phx-hook='CodeEditor']") |> render_hook("code_init", %{})
      assert_reply(lv, %{html: "<p>Partially merged</p>", theirs: theirs})
      assert theirs =~ "Ship in May"
    end

    test "a draft from before base tracking opens for comparison with the latest version", ctx do
      {:ok, saved} = Library.put_draft(ctx.scope, ctx.artifact.id, "<p>Legacy</p>")
      lv = open(ctx.conn, ctx.scope, ctx.artifact)
      lv |> element("#edit-code") |> render_click()
      assert has_element?(lv, "#saved-drafts", "Original version unknown")
      lv |> element("#resume-draft-#{saved.id}") |> render_click()
      element(lv, "[phx-hook='CodeEditor']") |> render_hook("code_init", %{})
      assert_reply(lv, %{html: "<p>Legacy</p>", theirs: theirs})
      assert theirs =~ "Ship in May"
    end

    test "resuming and saving in one tab leaves another tab's live preview intact", ctx do
      first = open(ctx.conn, ctx.scope, ctx.artifact)
      first |> element("#edit-code") |> render_click()
      first_editor = element(first, "[phx-hook='CodeEditor']")
      render_hook(first_editor, "code_changed", %{html: "<p>One</p>"})
      {_, _, first_id, :preview} = frame_token(first)

      second = open(ctx.conn, ctx.scope, ctx.artifact)
      second |> element("#edit-code") |> render_click()
      second |> element("#resume-draft-#{first_id}") |> render_click()
      {_, _, second_id, :preview} = frame_token(second)
      assert first_id != second_id

      second_editor = element(second, "[phx-hook='CodeEditor']")
      render_hook(second_editor, "code_changed", %{html: "<p>Two</p>"})
      assert Repo.get!(Draft, first_id).html == "<p>One</p>"
      assert Repo.get!(Draft, second_id).html == "<p>Two</p>"

      first |> element("#save-edit") |> render_click()
      render_hook(first_editor, "code_submit", %{html: "<p>One</p>"})
      first |> form("#review-form") |> render_submit()
      refute Repo.get(Draft, first_id)
      assert Repo.get!(Draft, second_id).html == "<p>Two</p>"
      assert has_element?(second, "#conflict-alert")
      second |> element("#discard-edit") |> render_click()
      refute Repo.get(Draft, second_id)
    end

    test "only the author sees their recoverable drafts", ctx do
      {:ok, saved} =
        Library.put_draft(ctx.scope, ctx.artifact.id, "<p>Private</p>", Ecto.UUID.generate(), 1)

      colleague = member_scope_fixture(ctx.scope.org, :editor)
      lv = open(log_in_user(ctx.conn, colleague.user), colleague, ctx.artifact)
      lv |> element("#edit-code") |> render_click()
      refute has_element?(lv, "#draft-recovery")

      assert {:error, :not_found} =
               Library.resume_draft(
                 colleague,
                 ctx.artifact.id,
                 saved.id,
                 Ecto.UUID.generate(),
                 []
               )
    end
  end

  describe "conflicts" do
    test "invalid merge buffers keep the conflict and editor available for correction", ctx do
      lv = open(ctx.conn, ctx.scope, ctx.artifact)
      lv |> element("#edit-code") |> render_click()
      editor = element(lv, "[phx-hook='CodeEditor']")

      {:ok, _} =
        Library.create_version(ctx.scope, ctx.artifact.id, 1, %{html: "<p>New</p>", source: :mcp})

      for {buffer, error} <- [{"", "Enter some HTML"}, {String.duplicate("a", 5_000_001), "5 MB"}] do
        lv |> element("#conflict-merge") |> render_click()
        render_hook(editor, "code_submit", %{html: buffer})
        assert has_element?(lv, "#flash-error", error)
        assert has_element?(lv, "#conflict-alert", "v1 → v2")
        assert has_element?(lv, "#editing-badge", "from v1")
      end

      lv |> element("#conflict-merge") |> render_click()
      render_hook(editor, "code_submit", %{html: "<p>Fixed</p>"})
      refute has_element?(lv, "#conflict-alert")
      assert has_element?(lv, "#editing-badge", "from v2")
    end

    test "a version saved meanwhile is flagged, and merging saves on top of it",
         %{conn: conn} = ctx do
      lv = open(conn, ctx.scope, ctx.artifact)
      lv |> element("#edit-text") |> render_click()
      lv |> element("#artifact-frame") |> render_hook("text_dirty", %{})

      theirs = "<h1>Plan v2</h1>\n<p>Ship in May.</p>\n"
      agent_scope = member_scope_fixture(ctx.scope.org, :editor)

      {:ok, _} =
        Library.create_version(agent_scope, ctx.artifact.id, 1, %{html: theirs, source: :mcp})

      assert has_element?(lv, "#conflict-alert", "v1 → v2")
      # The edit frame isn't reloaded under the person.
      assert {_, _, _, {:edit, _}} = frame_token(lv)

      lv |> element("#conflict-diff") |> render_click()
      assert has_element?(lv, "#diff-lines tr[data-op='ins']", "Plan v2")
      lv |> element("#diff-dialog .modal-action button") |> render_click()

      # Saving anyway is refused rather than overwriting v2.
      mine = "<h1>Plan</h1>\n<p>Ship in June.</p>\n"
      lv |> element("#save-edit") |> render_click()
      lv |> element("#artifact-frame") |> render_hook("text_html", %{html: mine})
      lv |> form("#review-form") |> render_submit()
      assert {:ok, %{number: 2}} = Library.get_version(ctx.scope, ctx.artifact.id)
      assert has_element?(lv, "#conflict-alert")

      lv |> element("#conflict-merge") |> render_click()
      assert_push_event(lv, "frame:serialize", %{})
      lv |> element("#artifact-frame") |> render_hook("text_html", %{html: mine})

      refute has_element?(lv, "#conflict-alert")
      assert has_element?(lv, "#editing-badge", "from v2")
      editor = element(lv, "[phx-hook='CodeEditor']")
      render_hook(editor, "code_init", %{})
      assert_reply(lv, %{html: ^mine, theirs: ^theirs})

      merged = "<h1>Plan v2</h1>\n<p>Ship in June.</p>\n"
      lv |> element("#save-edit") |> render_click()
      render_hook(editor, "code_submit", %{html: merged})
      lv |> form("#review-form") |> render_submit()

      assert {:ok, %{number: 3, html: ^merged}} = Library.get_version(ctx.scope, ctx.artifact.id)
    end
  end

  describe "history" do
    setup ctx do
      {:ok, _} =
        Library.create_version(ctx.scope, ctx.artifact.id, 1, %{
          html: "<h1>Plan</h1>\n<p>Cancelled.</p>\n",
          change_summary: "Cancel it",
          source: :mcp
        })

      :ok
    end

    test "lists versions, shows old ones and diffs", %{conn: conn} = ctx do
      lv = open(conn, ctx.scope, ctx.artifact)
      lv |> element("#toggle-history") |> render_click()

      assert has_element?(lv, "#version-2", "Cancel it")
      assert has_element?(lv, "#version-1")

      lv |> element("#version-1 button", "v1") |> render_click()
      assert has_element?(lv, "#viewing-old", "Viewing v1")
      {:ok, v1} = Library.get_version(ctx.scope, ctx.artifact.id, 1)
      assert {_, _, version_id, :view} = frame_token(lv)
      assert version_id == v1.id

      lv |> element("#version-2 button", "Changes") |> render_click()
      assert has_element?(lv, "#diff-lines tr[data-op='del']", "Ship in May.")
      assert has_element?(lv, "#diff-lines tr[data-op='ins']", "Cancelled.")
    end

    test "new publications keep the selected history document open", ctx do
      lv = open(ctx.conn, ctx.scope, ctx.artifact)
      lv |> element("#toggle-history") |> render_click()
      lv |> element("#version-1 button", "v1") |> render_click()
      selected = frame_token(lv)

      {:ok, latest} =
        Library.create_version(ctx.scope, ctx.artifact.id, 2, %{
          html: "<p>Later</p>",
          source: :mcp
        })

      assert has_element?(lv, "#viewing-old", "Viewing v1")
      assert has_element?(lv, "#viewing-old", "current version is v3")
      assert has_element?(lv, "#version-3")
      assert frame_token(lv) == selected
      lv |> element("#back-to-current") |> render_click()
      assert {_, _, current_id, :view} = frame_token(lv)
      assert current_id == latest.current_version_id
    end

    test "restores an old version as a new one", %{conn: conn} = ctx do
      lv = open(conn, ctx.scope, ctx.artifact)
      lv |> element("#toggle-history") |> render_click()
      lv |> element("#restore-1") |> render_click()

      assert {:ok, %{number: 3, source: :restore, restored_from_number: 1, html: html}} =
               Library.get_version(ctx.scope, ctx.artifact.id)

      assert html =~ "Ship in May."
      assert has_element?(lv, "#version-3", "restored v1")
    end

    test "viewers see history but can't restore", %{conn: conn} = ctx do
      viewer = member_scope_fixture(ctx.scope.org, :viewer)
      lv = conn |> log_in_user(viewer.user) |> open(ctx.scope, ctx.artifact)
      lv |> element("#toggle-history") |> render_click()

      assert has_element?(lv, "#version-1")
      refute has_element?(lv, "#restore-1")
    end
  end
end
