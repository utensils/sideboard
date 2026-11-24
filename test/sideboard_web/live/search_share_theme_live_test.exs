defmodule SideboardWeb.SearchShareThemeLiveTest do
  use SideboardWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Sideboard.LibraryFixtures
  import Sideboard.OrgsFixtures

  alias Sideboard.{Library, Themes}
  alias SideboardWeb.UserContent

  describe "library search" do
    test "pages through all matching artifacts", %{conn: conn} do
      scope = org_scope_fixture(:editor)
      for i <- 1..51, do: artifact_fixture(scope, title: "Roadmap #{i}")
      {:ok, lv, _} = conn |> log_in_user(scope.user) |> live(~p"/o/#{scope.org.slug}?q=Roadmap")
      assert has_element?(lv, "header", "51 artifacts")
      assert length(Floki.find(Floki.parse_fragment!(render(lv)), "#artifacts article")) == 50
      lv |> element("#next-page") |> render_click()
      assert has_element?(lv, "#previous-page")
      refute has_element?(lv, "#next-page")
      assert length(Floki.find(Floki.parse_fragment!(render(lv)), "#artifacts article")) == 1
    end

    test "shows matches with highlighted, escaped snippets", %{conn: conn} do
      scope = org_scope_fixture(:editor)

      hit =
        artifact_fixture(scope,
          title: "Budget",
          html: html_fixture("Travel <i>budget</i> for Q3")
        )

      miss = artifact_fixture(scope, title: "Other")

      {:ok, lv, _html} = conn |> log_in_user(scope.user) |> live(~p"/o/#{scope.org.slug}")
      lv |> form("#search-form", %{q: "budget"}) |> render_change()

      assert_patch(lv, ~p"/o/#{scope.org.slug}?q=budget")
      assert has_element?(lv, "#artifacts-#{hit.id}")
      refute has_element?(lv, "#artifacts-#{miss.id}")
      assert has_element?(lv, "#snippet-#{hit.id} mark", "budget")
    end
  end

  describe "share links" do
    setup %{conn: conn} do
      scope = org_scope_fixture(:editor)
      artifact = artifact_fixture(scope, title: "Public <report>")
      %{scope: scope, artifact: artifact, conn: conn}
    end

    test "editors share from the artifact page", %{conn: conn, scope: scope, artifact: a} do
      {:ok, lv, _html} =
        conn |> log_in_user(scope.user) |> live(~p"/o/#{scope.org.slug}/a/#{a.slug}")

      lv |> element("#open-share") |> render_click()
      refute has_element?(lv, "#share-url")
      lv |> element("#share-toggle") |> render_click()

      {:ok, shared} = Library.get_artifact(scope, a.id)
      assert has_element?(lv, "#share-url[value$='/s/#{shared.share_token}']")

      lv |> element("#regenerate-share") |> render_click()
      {:ok, regenerated} = Library.get_artifact(scope, a.id)
      refute regenerated.share_token == shared.share_token

      lv |> element("#share-toggle") |> render_click()
      refute has_element?(lv, "#share-url")
    end

    test "anyone with the link sees the current version, read-only",
         %{conn: conn, scope: scope, artifact: a} do
      {:ok, shared} = Library.share_artifact(scope, a.id)
      {:ok, lv, html} = live(conn, ~p"/s/#{shared.share_token}")

      assert has_element?(lv, "#shared-title", "Public <report>")
      refute html =~ "Public <report>"
      assert has_element?(lv, "#artifact-frame[data-comments=false]")
      lv |> element("#artifact-frame") |> render_hook("selection", %{anchor: %{quote: "report"}})
      assert has_element?(lv, "#shared-title")
      refute has_element?(lv, "#comments-panel")
      refute has_element?(lv, "#edit-text")

      [src] = html |> Floki.parse_document!() |> Floki.attribute("#artifact-frame iframe", "src")
      "/a/" <> token = URI.parse(src).path
      assert {:ok, {_, _, version_id, :view}} = UserContent.verify_token(token)
      assert version_id == a.current_version_id

      # New versions reach the open page; unsharing ends access.
      {:ok, _} = Library.create_version(scope, a.id, 1, %{html: "<p>2</p>", source: :mcp})
      refute render(lv) =~ token
      {:ok, _} = Library.unshare_artifact(scope, a.id)
      assert has_element?(lv, "#share-gone")
      refute has_element?(lv, "#artifact-frame")

      assert_raise SideboardWeb.ShareLive.NotFound, fn ->
        live(conn, ~p"/s/#{shared.share_token}")
      end
    end
  end

  describe "theme editor" do
    test "admins preview and save tokens", %{conn: conn} do
      scope = org_scope_fixture(:admin)

      {:ok, lv, _html} =
        conn |> log_in_user(scope.user) |> live(~p"/o/#{scope.org.slug}/settings/theme")

      lv
      |> form("#theme-form", theme: %{light: %{"--sb-color-primary" => "#ff0000"}})
      |> render_change()

      assert has_element?(lv, "#preview-light[style*='--sb-color-primary: #ff0000']")
      refute has_element?(lv, "#preview-dark[style*='#ff0000']")

      lv
      |> form("#theme-form", theme: %{shared: %{"--sb-radius" => "2px; } x {"}})
      |> render_change()

      assert has_element?(lv, "#theme-errors", "--sb-radius")
      refute has_element?(lv, "[style*='} x {']")

      lv
      |> form("#theme-form",
        theme: %{shared: %{"--sb-radius" => "2px"}, light: %{"--sb-color-primary" => "#ff0000"}}
      )
      |> render_submit()

      assert {:ok,
              %{light: %{"--sb-color-primary" => "#ff0000"}, shared: %{"--sb-radius" => "2px"}}} =
               Themes.get_theme(scope)
    end

    test "editors can't open it", %{conn: conn} do
      scope = org_scope_fixture(:editor)

      assert {:error, {_, %{to: _}}} =
               conn |> log_in_user(scope.user) |> live(~p"/o/#{scope.org.slug}/settings/theme")
    end
  end
end
