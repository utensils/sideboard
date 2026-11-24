defmodule Sideboard.LibraryTest do
  use Sideboard.DataCase, async: true

  import Sideboard.LibraryFixtures
  import Sideboard.OrgsFixtures
  import Sideboard.Tenancy

  alias Sideboard.Accounts.Scope
  alias Sideboard.Library
  alias Sideboard.Library.{Artifact, Version}

  setup do
    %{scope: org_scope_fixture(:editor)}
  end

  describe "create_artifact/2" do
    test "creates version 1 and points the artifact at it", %{scope: scope} do
      assert {:ok, artifact} =
               Library.create_artifact(scope, %{
                 title: "Q3 report",
                 description: "Numbers",
                 html: html_fixture("Revenue <b>up</b><script>alert(1)</script>"),
                 change_summary: "First draft",
                 source: :mcp,
                 tags: ["Finance", "finance ", "q3"]
               })

      assert artifact.current_version_number == 1
      assert artifact.slug =~ ~r/^q3-report-[a-z0-9]+$/
      assert artifact.created_by_user_id == scope.user.id
      assert artifact.tags |> Enum.map(& &1.name) |> Enum.sort() == ["Finance", "q3"]

      {:ok, version} = Library.get_version(scope, artifact.id)
      assert version.id == artifact.current_version_id
      assert version.number == 1
      assert version.author_user_id == scope.user.id
      assert version.html =~ "<script>alert(1)</script>"
      assert version.text_content == "Revenue up"
    end

    test "falls back to the HTML title", %{scope: scope} do
      assert {:ok, %{title: "Doc"}} =
               Library.create_artifact(scope, %{html: html_fixture(), source: :mcp})
    end

    test "validates both artifact and HTML", %{scope: scope} do
      assert {:error, changeset} =
               Library.create_artifact(scope, %{html: "<p>x</p>", source: :mcp})

      assert "can't be blank" in errors_on(changeset).title

      assert {:error, changeset} = Library.create_artifact(scope, %{title: "x", source: :mcp})
      assert "can't be blank" in errors_on(changeset).html
      assert Repo.aggregate(Artifact, :count) == 0
    end

    test "reuses tags case-insensitively across artifacts", %{scope: scope} do
      a = artifact_fixture(scope, tags: ["Design"])
      b = artifact_fixture(scope, tags: ["design"])
      assert hd(a.tags).id == hd(b.tags).id
      assert [%{name: "Design"}] = Library.list_tags(scope)
    end

    test "viewers cannot create" do
      viewer = org_scope_fixture(:viewer)

      assert {:error, :forbidden} =
               Library.create_artifact(viewer, %{title: "x", html: "x", source: :mcp})
    end

    test "rejects folders from another org", %{scope: scope} do
      other_folder = folder_fixture(org_scope_fixture())

      assert {:error, :folder_not_found} =
               Library.create_artifact(scope, %{
                 title: "x",
                 html: "x",
                 source: :mcp,
                 folder_id: other_folder.id
               })
    end
  end

  describe "create_version/4" do
    setup %{scope: scope} do
      %{artifact: artifact_fixture(scope)}
    end

    test "adds the next version on the current base", %{scope: scope, artifact: artifact} do
      assert {:ok, artifact} =
               Library.create_version(scope, artifact.id, 1, %{
                 html: html_fixture("v2"),
                 source: :web_code
               })

      assert artifact.current_version_number == 2
      assert {:ok, %{number: 2, html: html}} = Library.get_version(scope, artifact.id)
      assert html =~ "v2"
      assert {:ok, %{number: 1}} = Library.get_version(scope, artifact.id, 1)
      assert [%{number: 2}, %{number: 1}] = Library.list_versions(scope, artifact.id)
    end

    test "returns a conflict for a stale base and leaves content alone",
         %{scope: scope, artifact: artifact} do
      other = member_scope_fixture(scope.org, :editor)

      {:ok, _} =
        Library.create_version(other, artifact.id, 1, %{
          html: html_fixture("theirs"),
          change_summary: "Their edit",
          source: :mcp
        })

      assert {:error, {:conflict, conflict}} =
               Library.create_version(scope, artifact.id, 1, %{
                 html: html_fixture("mine"),
                 source: :mcp
               })

      assert conflict.base_version == 1
      assert conflict.current_version == 2
      assert [%Version{number: 2, change_summary: "Their edit"} = change] = conflict.changes_since
      assert change.author_user.id == other.user.id
      assert change.html == nil

      assert {:ok, %{html: html}} = Library.get_version(scope, artifact.id)
      assert html =~ "theirs"
      assert Repo.aggregate(Version, :count) == 2
    end

    test "maps a duplicate version number to a conflict", %{scope: scope, artifact: artifact} do
      # Simulate a writer that slipped past the row lock: the next number is
      # already taken even though the artifact still says version 1.
      Repo.insert!(%Version{
        org_id: artifact.org_id,
        artifact_id: artifact.id,
        number: 2,
        html: "x",
        source: :mcp
      })

      assert {:error, {:conflict, %{base_version: 1, current_version: 1}}} =
               Library.create_version(scope, artifact.id, 1, %{html: "y", source: :mcp})
    end

    # Under the SQL sandbox the tasks share one connection, so this checks that
    # every writer after the first sees a stale base, not real lock contention.
    test "concurrent writers on the same base: exactly one wins", %{
      scope: scope,
      artifact: artifact
    } do
      results =
        1..4
        |> Enum.map(fn i ->
          Task.async(fn ->
            Library.create_version(scope, artifact.id, 1, %{html: "v#{i}", source: :mcp})
          end)
        end)
        |> Enum.map(&Task.await/1)

      assert Enum.count(results, &match?({:ok, _}, &1)) == 1
      assert Enum.count(results, &match?({:error, {:conflict, _}}, &1)) == 3
    end

    test "viewers cannot write", %{scope: scope, artifact: artifact} do
      viewer = member_scope_fixture(scope.org, :viewer)

      assert {:error, :forbidden} =
               Library.create_version(viewer, artifact.id, 1, %{html: "x", source: :mcp})
    end

    test "agents need artifacts:write", %{scope: scope, artifact: artifact} do
      read_only = Scope.put_agent(scope, %{id: 1}, ["artifacts:read"])

      assert {:error, :insufficient_scope} =
               Library.create_version(read_only, artifact.id, 1, %{html: "x", source: :mcp})
    end
  end

  describe "update_artifact/4" do
    test "changes metadata without a new version", %{scope: scope} do
      artifact = artifact_fixture(scope, tags: ["a"])
      folder = folder_fixture(scope)

      assert {:ok, updated} =
               Library.update_artifact(scope, artifact.id, 1, %{
                 title: "Renamed",
                 folder_id: folder.id,
                 tags: ["b"]
               })

      assert updated.title == "Renamed"
      assert updated.slug == artifact.slug
      assert updated.folder_id == folder.id
      assert [%{name: "b"}] = updated.tags
      assert updated.current_version_number == 1
    end

    test "guards each metadata write and leaves HTML history unchanged", %{scope: scope} do
      artifact = artifact_fixture(scope, tags: ["draft"])
      base = artifact.current_version_number
      revision = artifact.metadata_revision

      assert {:ok, renamed} =
               Library.update_artifact(scope, artifact.id, base, %{title: "Reviewed"}, revision)

      assert {:error, {:metadata_conflict, %{current_metadata_revision: 2}}} =
               Library.update_artifact(scope, artifact.id, base, %{tags: ["late"]}, revision)

      assert {:ok, %{tags: [%{name: "draft"}]}} = Library.get_artifact(scope, artifact.id)

      assert {:ok, tagged} =
               Library.update_artifact(
                 scope,
                 artifact.id,
                 base,
                 %{tags: ["final"]},
                 renamed.metadata_revision
               )

      assert tagged.metadata_revision == 3
      assert [%{number: ^base}] = Library.list_versions(scope, artifact.id)
    end

    test "rejects a stale base", %{scope: scope} do
      artifact = artifact_fixture(scope)
      {:ok, _} = Library.create_version(scope, artifact.id, 1, %{html: "x", source: :mcp})

      assert {:error, {:conflict, %{current_version: 2}}} =
               Library.update_artifact(scope, artifact.id, 1, %{title: "Late"})
    end
  end

  describe "list_artifacts/2" do
    test "filters by folder and tag", %{scope: scope} do
      folder = folder_fixture(scope)
      in_folder = artifact_fixture(scope, folder_id: folder.id, tags: ["x"])
      loose = artifact_fixture(scope)

      assert scope |> Library.list_artifacts() |> Enum.map(& &1.id) |> Enum.sort() ==
               Enum.sort([in_folder.id, loose.id])

      assert [%{id: id}] = Library.list_artifacts(scope, folder_id: folder.id)
      assert id == in_folder.id
      assert [%{id: ^id}] = Library.list_artifacts(scope, tag: "X")
    end
  end

  describe "folders" do
    test "names are unique per parent, including at the root", %{scope: scope} do
      parent = folder_fixture(scope, name: "Reports")
      assert {:error, changeset} = Library.create_folder(scope, %{name: "reports"})
      assert errors_on(changeset).name != []

      assert {:ok, _} = Library.create_folder(scope, %{name: "Reports", parent_id: parent.id})
    end

    test "cannot move a folder inside itself", %{scope: scope} do
      a = folder_fixture(scope)
      b = folder_fixture(scope, parent_id: a.id)
      c = folder_fixture(scope, parent_id: b.id)

      assert {:error, changeset} = Library.update_folder(scope, a.id, %{parent_id: c.id})
      assert "can't be inside itself" in errors_on(changeset).parent_id
      assert {:error, changeset} = Library.update_folder(scope, a.id, %{parent_id: a.id})
      assert "can't be inside itself" in errors_on(changeset).parent_id
      assert {:ok, _} = Library.update_folder(scope, c.id, %{parent_id: nil})
    end

    test "deleting a folder moves its artifacts to the root", %{scope: scope} do
      folder = folder_fixture(scope)
      artifact = artifact_fixture(scope, folder_id: folder.id)

      assert {:ok, _} = Library.delete_folder(scope, folder.id)
      assert {:ok, %{folder_id: nil}} = Library.get_artifact(scope, artifact.id)
    end
  end

  describe "tenancy" do
    setup %{scope: scope} do
      folder = folder_fixture(scope)
      artifact = artifact_fixture(scope, folder_id: folder.id, tags: ["secret"])
      [tag] = artifact.tags
      %{other: org_scope_fixture(:owner), artifact: artifact, folder: folder, tag: tag}
    end

    test "another org can't read or change anything", %{
      other: other,
      artifact: a,
      folder: f,
      tag: t
    } do
      for fun <- [
            fn -> Library.get_artifact(other, a.id) end,
            fn -> Library.get_artifact_by_slug(other, a.slug) end,
            fn -> Library.get_version(other, a.id) end,
            fn -> Library.get_version(other, a.id, 1) end,
            fn -> Library.list_versions(other, a.id) end,
            fn -> Library.list_artifacts(other) end,
            fn -> Library.list_artifacts(other, folder_id: f.id) end,
            fn -> Library.list_artifacts(other, tag: "secret") end,
            fn -> Library.list_folders(other) end,
            fn -> Library.list_tags(other) end,
            fn -> Library.get_folder(other, f.id) end,
            fn -> Library.create_version(other, a.id, 1, %{html: "x", source: :mcp}) end,
            fn -> Library.update_artifact(other, a.id, 1, %{title: "pwned"}) end,
            fn -> Library.delete_artifact(other, a.id) end,
            fn -> Library.update_folder(other, f.id, %{name: "pwned"}) end,
            fn -> Library.delete_folder(other, f.id) end,
            fn -> Library.delete_tag(other, t.id) end,
            fn -> Library.subscribe_artifact(other, a.id) end
          ] do
        assert_cross_org_denied(fun)
      end
    end

    test "another org can't nest folders under ours", %{other: other, folder: f} do
      assert {:error, changeset} = Library.create_folder(other, %{name: "x", parent_id: f.id})
      assert "does not exist" in errors_on(changeset).parent_id
    end

    test "capability lookup requires all ids to agree", %{artifact: a} do
      assert {%Version{}, _org} =
               Library.get_version_by_capability(a.org_id, a.id, a.current_version_id)

      other = artifact_fixture(org_scope_fixture())
      assert nil == Library.get_version_by_capability(other.org_id, a.id, a.current_version_id)
      assert nil == Library.get_version_by_capability(a.org_id, other.id, a.current_version_id)
    end

    test "malformed ids are not found", %{scope: scope} do
      assert {:error, :not_found} = Library.get_artifact(scope, "nope")
      assert {:error, :not_found} = Library.create_version(scope, "nope", 1, %{html: "x"})
    end
  end
end
