defmodule SideboardWeb.ArtifactLiveTest do
  use SideboardWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Sideboard.LibraryFixtures
  import Sideboard.OrgsFixtures

  alias Sideboard.Library
  alias SideboardWeb.UserContent

  setup %{conn: conn} do
    scope = org_scope_fixture(:editor)
    %{scope: scope, conn: log_in_user(conn, scope.user)}
  end

  describe "index" do
    test "lists the org's artifacts with live thumbnails", %{conn: conn, scope: scope} do
      artifact = artifact_fixture(scope, title: "Roadmap", tags: ["planning"])
      _theirs = artifact_fixture(org_scope_fixture(), title: "Someone else's")

      {:ok, lv, html} = live(conn, ~p"/o/#{scope.org.slug}")

      assert has_element?(lv, "#artifacts-#{artifact.id}", "Roadmap")
      refute html =~ "Someone else&#39;s"

      assert has_element?(
               lv,
               "#artifacts-#{artifact.id} iframe[sandbox='#{UserContent.sandbox()}']"
             )

      [src] =
        html
        |> Floki.parse_document!()
        |> Floki.attribute("#artifacts-#{artifact.id} iframe", "src")

      assert URI.parse(src).host == UserContent.host()
    end

    test "filters by folder and tag", %{conn: conn, scope: scope} do
      folder = folder_fixture(scope, name: "Reports")
      in_folder = artifact_fixture(scope, folder_id: folder.id, title: "In folder")
      tagged = artifact_fixture(scope, tags: ["urgent"], title: "Tagged")

      {:ok, lv, _html} = live(conn, ~p"/o/#{scope.org.slug}")
      lv |> element("#library-sidebar a", "Reports") |> render_click()
      assert has_element?(lv, "#artifacts-#{in_folder.id}")
      refute has_element?(lv, "#artifacts-#{tagged.id}")

      lv |> element("#library-sidebar a", "urgent") |> render_click()
      assert has_element?(lv, "#artifacts-#{tagged.id}")
      refute has_element?(lv, "#artifacts-#{in_folder.id}")
    end

    test "editors create folders inside the current folder", %{conn: conn, scope: scope} do
      parent = folder_fixture(scope, name: "Reports")
      {:ok, lv, _html} = live(conn, ~p"/o/#{scope.org.slug}?folder=#{parent.id}")

      lv |> form("#new-folder-form", folder: %{name: "Q3"}) |> render_submit()

      assert [%{name: "Q3", parent_id: parent_id}] =
               scope |> Library.list_folders() |> Enum.filter(&(&1.name == "Q3"))

      assert parent_id == parent.id
      assert has_element?(lv, "#library-sidebar a.menu-active", "Q3")
    end

    test "viewers don't get the folder form", %{conn: conn, scope: scope} do
      viewer = member_scope_fixture(scope.org, :viewer)
      {:ok, lv, _html} = conn |> log_in_user(viewer.user) |> live(~p"/o/#{scope.org.slug}")
      refute has_element?(lv, "#new-folder-form")
      assert has_element?(lv, "#reviewer-onboarding")
      refute has_element?(lv, "#onboarding-mcp")
    end

    test "shows publications in an open library and respects its active filter", %{
      conn: conn,
      scope: scope
    } do
      {:ok, lv, _} = live(conn, ~p"/o/#{scope.org.slug}")
      first = artifact_fixture(scope)
      assert has_element?(lv, "#artifacts-#{first.id}")
      render_patch(lv, ~p"/o/#{scope.org.slug}?tag=design")
      hidden = artifact_fixture(scope)
      visible = artifact_fixture(scope, tags: ["design"])
      assert has_element?(lv, "#artifacts-#{visible.id}")
      refute has_element?(lv, "#artifacts-#{hidden.id}")
    end

    test "team admins can invite into the workspace they just opened", %{conn: conn} do
      admin = org_scope_fixture(:admin)
      {:ok, lv, _} = conn |> log_in_user(admin.user) |> live(~p"/o/#{admin.org.slug}")
      assert has_element?(lv, "#onboarding-invite[href='/o/#{admin.org.slug}/settings/members']")
      refute has_element?(lv, "#onboarding a[href='/orgs/new']")
    end

    test "shows an empty state with setup instructions for Claude Code, Codex and Antigravity", %{
      conn: conn,
      scope: scope
    } do
      {:ok, lv, _html} = live(conn, ~p"/o/#{scope.org.slug}")
      assert has_element?(lv, "#artifacts-empty")

      assert has_element?(
               lv,
               "#onboarding-mcp-command",
               "claude mcp add --transport http sideboard"
             )

      lv |> element("#onboarding-mcp-tab-codex") |> render_click()
      assert has_element?(lv, "#onboarding-mcp-command", "codex mcp add sideboard --url")

      lv |> element("#onboarding-mcp-tab-antigravity") |> render_click()
      assert has_element?(lv, "#onboarding-mcp-command", "agy mcp add sideboard")
      assert has_element?(lv, "#onboarding-mcp-config", ~s("serverUrl"))
    end
  end

  describe "show" do
    test "frames the artifact from the usercontent origin and escapes metadata",
         %{conn: conn, scope: scope} do
      artifact =
        artifact_fixture(scope,
          title: "<script>alert('t')</script>",
          description: "<img src=x onerror=alert(1)>"
        )

      {:ok, lv, html} = live(conn, ~p"/o/#{scope.org.slug}/a/#{artifact.slug}")

      refute html =~ "<script>alert('t')</script>"
      refute html =~ "<img src=x"
      assert has_element?(lv, "#artifact-title", "<script>alert('t')</script>")
      assert has_element?(lv, "#artifact-description", "<img src=x onerror=alert(1)>")

      [iframe] = html |> Floki.parse_document!() |> Floki.find("#artifact-frame iframe")
      assert Floki.attribute(iframe, "sandbox") == ["allow-scripts allow-popups allow-forms"]
      [src] = Floki.attribute(iframe, "src")
      assert URI.parse(src).host == UserContent.host()

      # The token serves exactly this artifact's current version.
      "/a/" <> token = URI.parse(src).path
      assert {:ok, {org_id, artifact_id, version_id, :view}} = UserContent.verify_token(token)

      assert {org_id, artifact_id, version_id} ==
               {scope.org.id, artifact.id, artifact.current_version_id}
    end

    test "reloads the frame when a new version lands", %{conn: conn, scope: scope} do
      artifact = artifact_fixture(scope)
      {:ok, lv, _html} = live(conn, ~p"/o/#{scope.org.slug}/a/#{artifact.slug}")
      assert has_element?(lv, "#artifact-version", "v1")

      {:ok, updated} = Library.create_version(scope, artifact.id, 1, %{html: "v2", source: :mcp})

      assert render(lv) =~ "v2 ·"

      [src] =
        lv
        |> render()
        |> Floki.parse_document!()
        |> Floki.attribute("#artifact-frame iframe", "src")

      "/a/" <> token = URI.parse(src).path
      assert {:ok, {_, _, version_id, :view}} = UserContent.verify_token(token)
      assert version_id == updated.current_version_id
    end

    test "artifacts from other orgs are not found", %{conn: conn, scope: scope} do
      theirs = artifact_fixture(org_scope_fixture())

      assert {:error, {:live_redirect, %{to: to, flash: flash}}} =
               live(conn, ~p"/o/#{scope.org.slug}/a/#{theirs.slug}")

      assert to == ~p"/o/#{scope.org.slug}"
      assert flash["error"] =~ "doesn't exist"
    end
  end
end
