defmodule Sideboard.LibraryEditingTest do
  use Sideboard.DataCase, async: true

  import Sideboard.LibraryFixtures
  import Sideboard.OrgsFixtures
  import Sideboard.Tenancy

  alias Sideboard.Library
  alias Sideboard.Library.Diff

  setup do
    scope = org_scope_fixture(:editor)

    %{
      scope: scope,
      artifact: artifact_fixture(scope, html: "<h1>Plan</h1>\n<p>Ship in May.</p>\n")
    }
  end

  describe "edit_artifact/5" do
    test "applies replacements in order as a new version", %{scope: scope, artifact: a} do
      assert {:ok, %{current_version_number: 2}} =
               Library.edit_artifact(
                 scope,
                 a.id,
                 1,
                 [
                   %{old_string: "May", new_string: "June"},
                   %{"old_string" => "Ship in June.", "new_string" => "Ship in June. Maybe."},
                   %{old_string: "<h1>Plan</h1>\n", new_string: ""}
                 ],
                 %{change_summary: "Slip a month", source: :mcp}
               )

      {:ok, v2} = Library.get_version(scope, a.id)
      assert v2.html == "<p>Ship in June. Maybe.</p>\n"
      assert v2.change_summary == "Slip a month"
    end

    test "fails without saving when a match is missing or ambiguous", %{scope: scope, artifact: a} do
      assert {:error, {:edit_failed, %{index: 1, matches: 0}}} =
               Library.edit_artifact(scope, a.id, 1, [
                 %{old_string: "May", new_string: "June"},
                 %{old_string: "May", new_string: "July"}
               ])

      assert {:error, {:edit_failed, %{index: 0, matches: 2}}} =
               Library.edit_artifact(scope, a.id, 1, [%{old_string: "p>", new_string: "x"}])

      assert {:error, {:edit_failed, %{index: 0, matches: 0}}} =
               Library.edit_artifact(scope, a.id, 1, [%{old_string: "", new_string: "x"}])

      assert {:ok, %{number: 1}} = Library.get_version(scope, a.id)
    end

    test "checks the base before applying edits", %{scope: scope, artifact: a} do
      {:ok, _} =
        Library.create_version(scope, a.id, 1, %{html: "<p>Ship in May.</p>", source: :mcp})

      assert {:error, {:conflict, %{current_version: 2}}} =
               Library.edit_artifact(scope, a.id, 1, [%{old_string: "May", new_string: "June"}])
    end
  end

  describe "restore_version/5" do
    test "copies an old version forward", %{scope: scope, artifact: a} do
      {:ok, _} = Library.create_version(scope, a.id, 1, %{html: "<p>v2</p>", source: :mcp})

      assert {:ok, %{current_version_number: 3}} = Library.restore_version(scope, a.id, 1, 2)
      {:ok, v3} = Library.get_version(scope, a.id)
      assert v3.html == "<h1>Plan</h1>\n<p>Ship in May.</p>\n"
      assert v3.source == :restore
      assert v3.restored_from_number == 1
      assert v3.change_summary == "Restored version 1"

      assert {:error, :version_not_found} = Library.restore_version(scope, a.id, 9, 3)
    end
  end

  describe "search_artifacts/3" do
    test "matches all words across title, description and text", %{scope: scope, artifact: a} do
      roadmap =
        artifact_fixture(scope,
          title: "Roadmap 2027",
          description: "What we build next",
          html: "<p>Search will get faster and 100% better.</p>",
          tags: ["planning"]
        )

      assert [{%{id: id}, snippet}] = Library.search_artifacts(scope, "faster better")
      assert id == roadmap.id
      assert snippet =~ "faster"

      assert [{%{id: ^id}, _}] = Library.search_artifacts(scope, "100%")
      assert [] = Library.search_artifacts(scope, "50%")
      assert [{%{id: ^id}, _}] = Library.search_artifacts(scope, "roadmap", tags: ["Planning"])
      assert [] = Library.search_artifacts(scope, "roadmap", tags: ["planning", "other"])
      assert [{%{id: plan_id}, _}] = Library.search_artifacts(scope, "May")
      assert plan_id == a.id
      assert length(Library.search_artifacts(scope, "", limit: 1)) == 1
    end

    test "ranks title matches first", %{scope: scope} do
      body = artifact_fixture(scope, title: "Notes", html: "<p>budget details</p>")
      title = artifact_fixture(scope, title: "Budget", html: "<p>numbers</p>")

      assert [{first, _}, {second, _}] = Library.search_artifacts(scope, "budget")
      assert {first.id, second.id} == {title.id, body.id}
    end
  end

  test "diff stats and summary" do
    assert Diff.stats("a\nb\nc", "a\nB\nc\nd") == %{added: 2, removed: 1}
    assert Diff.summary("a", "a") == "+0 −0 lines"

    big_old = Enum.map_join(1..4000, "\n", &"line #{&1}")
    big_new = big_old <> "\nextra"
    assert Diff.stats(big_old, big_new) == %{added: 1, removed: 0}
  end

  describe "Diff.hunks/3" do
    test "numbers both sides and keeps context around each change" do
      old = Enum.map_join(1..20, "\n", &"l#{&1}")
      new = old |> String.replace("l3\n", "l3 changed\n") |> String.replace("l18", "l18\nnew")

      assert [first, second] = Diff.hunks(old, new, context: 2)

      assert first == [
               {:eq, 1, 1, "l1"},
               {:eq, 2, 2, "l2"},
               {:del, 3, nil, "l3"},
               {:ins, nil, 3, "l3 changed"},
               {:eq, 4, 4, "l4"},
               {:eq, 5, 5, "l5"}
             ]

      assert second == [
               {:eq, 17, 17, "l17"},
               {:eq, 18, 18, "l18"},
               {:ins, nil, 19, "new"},
               {:eq, 19, 20, "l19"},
               {:eq, 20, 21, "l20"}
             ]
    end

    test "is empty for identical documents and summarised when too large" do
      assert Diff.hunks("a\nb", "a\nb") == []
      big = Enum.map_join(1..3000, "\n", &"line #{&1}")
      assert {:too_large, %{added: 1, removed: 0}} = Diff.hunks(big, big <> "\nmore")
    end
  end

  describe "drafts" do
    test "one per person, overwritten, and only for writers", %{scope: scope, artifact: a} do
      assert {:ok, first} = Library.put_draft(scope, a.id, "<p>1</p>")
      assert {:ok, second} = Library.put_draft(scope, a.id, "<p>2</p>")
      assert first.id == second.id

      assert {%{html: "<p>2</p>"}, _org} =
               Library.get_draft_by_capability(a.org_id, a.id, first.id)

      viewer = member_scope_fixture(scope.org, :viewer)
      assert {:error, :forbidden} = Library.put_draft(viewer, a.id, "<p>x</p>")
      assert_cross_org_denied(fn -> Library.put_draft(org_scope_fixture(), a.id, "<p>x</p>") end)

      :ok = Library.delete_draft(scope, a.id)
      refute Library.get_draft_by_capability(a.org_id, a.id, first.id)
    end
  end

  test "another org can't edit, restore or search", %{scope: scope, artifact: a} do
    other = org_scope_fixture()

    for fun <- [
          fn ->
            Library.edit_artifact(other, a.id, 1, [%{old_string: "May", new_string: "x"}])
          end,
          fn -> Library.restore_version(other, a.id, 1, 1) end,
          fn -> Library.search_artifacts(other, "May") end,
          fn -> Library.diff_summary(other, a.id, 1, 1) end,
          fn -> Library.diff_versions(other, a.id, 1, 1) end
        ] do
      assert_cross_org_denied(fun)
    end

    assert {:ok, _} = Library.diff_summary(scope, a.id, 1, 1)
  end
end
