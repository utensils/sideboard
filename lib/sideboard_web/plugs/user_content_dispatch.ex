defmodule SideboardWeb.Plugs.UserContentDispatch do
  @moduledoc """
  Serves requests for the usercontent host and halts.

  It is the first plug in `SideboardWeb.Endpoint`, ahead of static files, the
  live reloader (which would inject its script into artifacts), the request
  logger cookie and the session. Nothing from the app's pipeline ever runs for
  usercontent requests.
  """
  @behaviour Plug

  import Plug.Conn

  alias Sideboard.Library
  alias SideboardWeb.UserContent

  @impl true
  def init(opts), do: opts

  @impl true
  def call(%Plug.Conn{host: host} = conn, _opts) do
    if host == UserContent.host() do
      conn |> serve() |> halt()
    else
      conn
    end
  end

  defp serve(%{method: method, path_info: ["a", token]} = conn) when method in ["GET", "HEAD"] do
    case UserContent.verify_token(token) do
      {:ok, {org_id, artifact_id, id, mode}} ->
        serve_document(conn, org_id, artifact_id, id, mode)

      {:error, _} ->
        not_found(conn)
    end
  end

  defp serve(%{method: method, path_info: ["robots.txt"]} = conn)
       when method in ["GET", "HEAD"] do
    conn
    |> put_common_headers("default-src 'none'")
    |> put_resp_content_type("text/plain")
    |> send_resp(200, "User-agent: *\nDisallow: /\n")
  end

  defp serve(conn), do: not_found(conn)

  defp serve_document(conn, org_id, artifact_id, version_id, :view) do
    case Library.get_version_by_capability(org_id, artifact_id, version_id) do
      {version, org} -> send_document(conn, version.html, UserContent.csp(org.cdn_allowlist), [])
      nil -> not_found(conn)
    end
  end

  defp serve_document(conn, org_id, artifact_id, draft_id, :preview) do
    case Library.get_draft_by_capability(org_id, artifact_id, draft_id) do
      {draft, org} -> send_document(conn, draft.html, UserContent.csp(org.cdn_allowlist), [])
      nil -> not_found(conn)
    end
  end

  # Only the bridge runs, by nonce: the artifact's own scripts stay inert.
  defp serve_document(conn, org_id, artifact_id, version_id, {:edit, secret}) do
    case Library.get_version_by_capability(org_id, artifact_id, version_id) do
      {version, org} ->
        nonce = Base.url_encode64(:crypto.strong_rand_bytes(16), padding: false)
        csp = UserContent.csp(org.cdn_allowlist, nonce)
        send_document(conn, version.html, csp, mode: :edit, secret: secret, nonce: nonce)

      nil ->
        not_found(conn)
    end
  end

  defp serve_document(conn, _org_id, _artifact_id, _id, _mode), do: not_found(conn)

  defp send_document(conn, html, csp, bridge_opts) do
    conn
    |> put_common_headers(csp)
    |> put_resp_content_type("text/html")
    |> send_resp(200, UserContent.inject_bridge(html, bridge_opts))
  end

  defp not_found(conn) do
    conn
    |> put_common_headers("default-src 'none'")
    |> put_resp_content_type("text/plain")
    |> send_resp(404, "Not found")
  end

  defp put_common_headers(conn, csp) do
    conn
    |> put_resp_header("content-security-policy", csp)
    |> put_resp_header("x-content-type-options", "nosniff")
    |> put_resp_header("referrer-policy", "no-referrer")
    |> put_resp_header("cache-control", "private, no-store")
    |> put_resp_header(
      "permissions-policy",
      "camera=(), microphone=(), geolocation=(), usb=(), payment=(), clipboard-read=()"
    )
  end
end
