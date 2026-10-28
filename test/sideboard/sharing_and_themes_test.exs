defmodule Sideboard.SharingAndThemesTest do
  use Sideboard.DataCase, async: true

  import Sideboard.LibraryFixtures
  import Sideboard.OrgsFixtures
  import Sideboard.Tenancy

  alias Sideboard.{Library, Themes}

  describe "full-text search" do
    setup do
      scope = org_scope_fixture(:editor)

      shipping =
        artifact_fixture(scope,
          title: "Shipping plan",
          html: html_fixture("We ship the new billing flow in May.")
        )

      mention =
        artifact_fixture(scope,
          title: "Notes",
          html: html_fixture("Someone asked about shipping dates.")
        )

      %{scope: scope, shipping: shipping, mention: mention}
    end

    test "stems, matches prefixes and ranks titles first", %{scope: scope} = ctx do
      assert [{first, _}, {second, _}] = Library.search_artifacts(scope, "ships")
      assert {first.id, second.id} == {ctx.shipping.id, ctx.mention.id}

      assert [{%{id: id}, _}] = Library.search_artifacts(scope, "bill")
      assert id == ctx.shipping.id

      # Stopwords and exact words still match.
      assert [{%{id: ^id}, _}] = Library.search_artifacts(scope, "may")
    end

    test "highlights matches as segments, never HTML", %{scope: scope} do
      artifact_fixture(scope,
        title: "Escapes",
        html: html_fixture("&lt;b&gt;quokka&lt;/b&gt; facts")
      )

      assert [{_, segments}] = Library.search_artifacts(scope, "quokka", highlight: true)
      assert {:match, "quokka"} in segments
      # ts_headline drops tag-like text rather than echoing markup back.
      refute Enum.map_join(segments, &elem(&1, 1)) =~ "<"

      assert [{_, plain}] = Library.search_artifacts(scope, "quokka")
      assert plain =~ "quokka"
      refute plain =~ "\uE000"
    end

    test "keeps the index current as titles and versions change", %{scope: scope} = ctx do
      {:ok, _} =
        Library.create_version(scope, ctx.mention.id, 1, %{html: "<p>wombats</p>", source: :mcp})

      assert [{%{id: id}, _}] = Library.search_artifacts(scope, "wombats")
      assert id == ctx.mention.id
      assert [{%{id: ^id}, _} | _] = Library.search_artifacts(scope, "notes")

      {:ok, _} = Library.update_artifact(scope, ctx.mention.id, 2, %{title: "Marsupials"})
      assert [{%{id: ^id}, _}] = Library.search_artifacts(scope, "marsupial")
    end

    test "never crosses orgs", %{shipping: shipping} do
      assert_cross_org_denied(fn -> Library.search_artifacts(org_scope_fixture(), "shipping") end)
      assert shipping
    end
  end

  describe "share links" do
    setup do
      scope = org_scope_fixture(:editor)
      %{scope: scope, artifact: artifact_fixture(scope)}
    end

    test "share, regenerate and unshare", %{scope: scope, artifact: a} do
      assert {:error, :not_found} = Library.get_shared_artifact("nope")

      {:ok, shared} = Library.share_artifact(scope, a.id)
      assert shared.visibility == :public_link
      assert {:ok, %{id: id}} = Library.get_shared_artifact(shared.share_token)
      assert id == a.id

      # Sharing again keeps the link; regenerating replaces it.
      {:ok, again} = Library.share_artifact(scope, a.id)
      assert again.share_token == shared.share_token
      {:ok, fresh} = Library.share_artifact(scope, a.id, regenerate: true)
      refute fresh.share_token == shared.share_token
      assert {:error, :not_found} = Library.get_shared_artifact(shared.share_token)

      {:ok, _} = Library.unshare_artifact(scope, a.id)
      assert {:error, :not_found} = Library.get_shared_artifact(fresh.share_token)
      {:ok, reshared} = Library.share_artifact(scope, a.id)
      refute reshared.share_token == fresh.share_token
    end

    test "needs write access in the artifact's org", %{scope: scope, artifact: a} do
      viewer = member_scope_fixture(scope.org, :viewer)
      assert {:error, :forbidden} = Library.share_artifact(viewer, a.id)
      assert_cross_org_denied(fn -> Library.share_artifact(org_scope_fixture(), a.id) end)
      assert_cross_org_denied(fn -> Library.unshare_artifact(org_scope_fixture(), a.id) end)
    end
  end

  describe "themes" do
    test "admins override tokens; everyone reads the merged theme" do
      admin = org_scope_fixture(:admin)
      editor = member_scope_fixture(admin.org, :editor)

      assert {:ok, theme} =
               Themes.update_theme(admin, %{
                 "light" => %{"--sb-color-primary" => "#112233"},
                 "shared" => %{
                   "--sb-radius" => "4px",
                   "--sb-font-sans" => ~s("Inter", sans-serif)
                 }
               })

      assert theme.light["--sb-color-primary"] == "#112233"
      assert theme.light["--sb-color-bg"] == Themes.defaults().light["--sb-color-bg"]
      assert {:ok, ^theme} = Themes.get_theme(editor)

      # Other orgs keep the defaults.
      assert {:ok, other} = Themes.get_theme(org_scope_fixture())
      assert other == Themes.defaults()

      assert {:error, :forbidden} =
               Themes.update_theme(editor, %{"light" => %{"--sb-color-primary" => "#000000"}})

      assert {:ok, reset} = Themes.reset_theme(admin)
      assert reset == Themes.defaults()
    end

    test "rejects unknown tokens and values that could escape CSS" do
      admin = org_scope_fixture(:admin)

      for {set, name, value} <- [
            {"light", "--sb-color-primary", "red"},
            {"light", "--sb-color-primary", "#123456; background: url(x)"},
            {"dark", "--sb-color-bg", "#fff"},
            {"shared", "--sb-radius", "4px; } body { display: none"},
            {"shared", "--sb-font-sans", "</style><script>"},
            {"shared", "--sb-font-sans", "url(https://evil.example/x)"},
            {"light", "--sb-made-up", "#123456"}
          ] do
        assert {:error, [{_, ^name, _}]} = Themes.update_theme(admin, %{set => %{name => value}}),
               "#{name}: #{value} was accepted"
      end

      assert {:ok, theme} = Themes.get_theme(admin)
      assert theme == Themes.defaults()
    end
  end
end
