defmodule SideboardWeb.Plugs.UserContentDispatchTest do
  use SideboardWeb.ConnCase, async: true

  import Sideboard.LibraryFixtures
  import Sideboard.OrgsFixtures

  alias Sideboard.Library
  alias SideboardWeb.UserContent

  setup do
    scope = org_scope_fixture(:editor)

    artifact =
      artifact_fixture(scope, html: html_fixture("<script>document.title = 'hi'</script>"))

    {:ok, version} = Library.get_version(scope, artifact.id)
    %{scope: scope, artifact: artifact, version: version}
  end

  defp usercontent_path(url), do: URI.parse(url).path
  defp usercontent(path), do: "http://#{UserContent.host()}#{path}"

  test "serves the artifact with a strict, isolated response", %{conn: conn, version: version} do
    conn = get(conn, usercontent(usercontent_path(UserContent.version_url(version))))

    assert conn.status == 200
    assert conn.halted
    assert get_resp_header(conn, "content-type") == ["text/html; charset=utf-8"]
    assert get_resp_header(conn, "set-cookie") == []
    assert get_resp_header(conn, "x-frame-options") == []
    assert get_resp_header(conn, "x-content-type-options") == ["nosniff"]
    assert get_resp_header(conn, "referrer-policy") == ["no-referrer"]
    assert get_resp_header(conn, "cache-control") == ["private, no-store"]

    [csp] = get_resp_header(conn, "content-security-policy")
    assert csp =~ "default-src 'none'"
    assert csp =~ "connect-src 'none'"
    assert csp =~ "form-action 'none'"
    assert csp =~ "frame-ancestors #{SideboardWeb.Endpoint.url()}"
    assert csp =~ "sandbox allow-scripts allow-popups allow-forms"
    assert csp =~ "script-src 'unsafe-inline' 'unsafe-eval' https://cdnjs.cloudflare.com"

    # The stored HTML comes through untouched, with the bridge added at serve time.
    assert conn.resp_body =~ "<script>document.title = 'hi'</script>"
    assert conn.resp_body =~ ~r{<script data-sideboard-bridge>.*</script></body>}s
    assert conn.resp_body =~ Jason.encode!(SideboardWeb.Endpoint.url(), escape: :html_safe)
    refute version.html =~ "data-sideboard-bridge"

    # The session plug never ran, so there is nothing to leak.
    refute Map.has_key?(conn.private, :plug_session)
  end

  test "uses the org's CDN allowlist", %{conn: conn, scope: scope, version: version} do
    {:ok, _} = Sideboard.Orgs.update_org(%{scope | role: :owner}, %{cdn_allowlist: ["esm.sh"]})
    conn = get(conn, usercontent(usercontent_path(UserContent.version_url(version))))

    [csp] = get_resp_header(conn, "content-security-policy")
    assert csp =~ "https://esm.sh"
    refute csp =~ "cdnjs"
  end

  test "rejects tampered, expired, mismatched and unknown tokens",
       %{conn: conn, version: version} do
    url = UserContent.version_url(version)

    tampered = usercontent_path(url) <> "x"
    assert get(conn, usercontent(tampered)).status == 404

    expired =
      Phoenix.Token.sign(
        SideboardWeb.Endpoint,
        "usercontent",
        {version.org_id, version.artifact_id, version.id, :view},
        signed_at: System.system_time(:second) - 601
      )

    assert get(conn, usercontent("/a/#{expired}")).status == 404

    other = artifact_fixture(org_scope_fixture())

    mismatched =
      UserContent.version_url(%{
        org_id: other.org_id,
        artifact_id: version.artifact_id,
        id: version.id
      })

    assert get(conn, usercontent(usercontent_path(mismatched))).status == 404

    # A token from another purpose (e.g. a LiveView session token) is refused.
    wrong_salt = Phoenix.Token.sign(SideboardWeb.Endpoint, "user socket", {1, 2, 3, :view})
    assert get(conn, usercontent("/a/#{wrong_salt}")).status == 404
  end

  test "edit mode lets only the bridge run, signed with the frame's secret",
       %{conn: conn, version: version} do
    url = UserContent.version_url(version, {:edit, "s3cret"})
    conn = get(conn, usercontent(usercontent_path(url)))

    assert conn.status == 200
    [csp] = get_resp_header(conn, "content-security-policy")
    # No inline, eval or CDN scripts: only the nonce.
    [_, nonce] = Regex.run(~r/script-src 'nonce-([^']+)';/, csp)
    assert csp =~ "connect-src 'none'"
    assert csp =~ "sandbox allow-scripts"

    assert conn.resp_body =~ ~s(<script data-sideboard-bridge nonce="#{nonce}">)
    assert conn.resp_body =~ ~s("secret":"s3cret")
    assert conn.resp_body =~ ~s("mode":"edit")
    # The artifact's own script is still in the document, just inert.
    assert conn.resp_body =~ "<script>document.title = 'hi'</script>"

    # Each response gets its own nonce.
    [csp2] =
      conn
      |> recycle()
      |> get(usercontent(usercontent_path(url)))
      |> get_resp_header("content-security-policy")

    refute csp2 == csp
  end

  test "serves drafts as previews, and only with all ids agreeing",
       %{conn: conn, scope: scope, artifact: artifact} do
    {:ok, draft} = Library.put_draft(scope, artifact.id, "<p>Draft</p>")
    conn = get(conn, usercontent(usercontent_path(UserContent.draft_url(draft))))

    assert conn.status == 200
    assert conn.resp_body =~ "<p>Draft</p>"
    [csp] = get_resp_header(conn, "content-security-policy")
    assert csp =~ "script-src 'unsafe-inline'"

    other = artifact_fixture(org_scope_fixture())
    forged = UserContent.draft_url(%{draft | org_id: other.org_id})
    assert get(build_conn(), usercontent(usercontent_path(forged))).status == 404

    # A draft id is never accepted as a version id, or the reverse.
    as_version =
      Phoenix.Token.sign(
        SideboardWeb.Endpoint,
        "usercontent",
        {draft.org_id, draft.artifact_id, draft.id, :view}
      )

    refute get(build_conn(), usercontent("/a/#{as_version}")).resp_body =~ "<p>Draft</p>"
  end

  test "no app routes exist on the usercontent host", %{conn: conn} do
    for path <- ["/", "/users/log-in", "/assets/js/app.js", "/dev/mailbox"] do
      conn = get(conn, usercontent(path))
      assert conn.status == 404, "expected 404 for #{path}"
      assert get_resp_header(conn, "set-cookie") == []
    end

    assert get(conn, usercontent("/robots.txt")).resp_body =~ "Disallow: /"
  end

  # Phoenix dispatches sockets before any endpoint plug, so the LiveView socket
  # is shielded by check_origin (the app host only) rather than by this plug.
  @tag :capture_log
  test "the LiveView socket refuses the usercontent origin", %{conn: conn} do
    for origin <- [UserContent.origin(), "null"] do
      conn =
        conn
        |> put_req_header("origin", origin)
        |> get(usercontent("/live/longpoll?vsn=2.0.0"))

      # Long-polling reports refusals in the body.
      assert %{"status" => 403} = Jason.decode!(conn.resp_body), "origin #{origin} was allowed"
      assert get_resp_header(conn, "set-cookie") == []
    end
  end

  test "artifact URLs don't exist on the app host", %{conn: conn, version: version} do
    path = usercontent_path(UserContent.version_url(version))
    assert get(conn, path).status == 404
  end

  describe "inject_bridge/1" do
    test "goes before the last </body>, or at the end" do
      assert UserContent.inject_bridge("<body>a</body>x</body>") =~
               ~r{^<body>a</body>x<script data-sideboard-bridge>.*</script></body>$}s

      assert UserContent.inject_bridge("<p>no body</p>") =~
               ~r{^<p>no body</p><script data-sideboard-bridge>.*</script>$}s
    end
  end
end
