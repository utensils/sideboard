defmodule SideboardWeb.UserContent do
  @moduledoc """
  The usercontent origin, where artifacts are served.

  Artifacts are untrusted HTML, so they never run on the app origin. They are
  served from a separate host (`usercontent.localhost` in dev) that has no
  session, no cookies and no LiveView, and are framed by the app with
  `sandbox="allow-scripts allow-popups allow-forms"` (no `allow-same-origin`,
  so the frame's origin is opaque).

  Access is a short-lived `Phoenix.Token` naming the org, artifact, version
  and mode, minted by the app for a member who can read the artifact.
  """

  alias SideboardWeb.Endpoint

  @salt "usercontent"
  @max_age 600
  @sandbox "allow-scripts allow-popups allow-forms"

  @external_resource bridge_path = Path.join(:code.priv_dir(:sideboard), "usercontent/bridge.js")
  @bridge File.read!(bridge_path)

  def host, do: Application.fetch_env!(:sideboard, :usercontent_host)

  @doc """
  The usercontent origin, using the app endpoint's scheme and port.
  """
  def origin do
    Endpoint.struct_url()
    |> Map.put(:host, host())
    |> URI.to_string()
  end

  def app_origin, do: Endpoint.url()

  def sandbox, do: @sandbox

  @doc """
  A URL that serves `version` of an artifact for the next ten minutes.
  """
  def version_url(%{org_id: org_id, artifact_id: artifact_id, id: version_id}, mode \\ :view) do
    token = Phoenix.Token.sign(Endpoint, @salt, {org_id, artifact_id, version_id, mode})
    origin() <> "/a/" <> token
  end

  def verify_token(token) do
    case Phoenix.Token.verify(Endpoint, @salt, token, max_age: @max_age) do
      {:ok, {org_id, artifact_id, version_id, mode}} ->
        {:ok, {org_id, artifact_id, version_id, mode}}

      _ ->
        {:error, :invalid}
    end
  end

  @doc """
  The Content-Security-Policy for an artifact.

  Inline scripts and styles run (artifacts are self-contained), plus anything
  from the org's CDN allowlist. Network access is otherwise closed:
  `connect-src`, `form-action` and image hosts are locked down so an artifact
  can't send what it sees anywhere. Only the app may frame it, and the
  `sandbox` directive applies the iframe's sandbox even when the URL is opened
  directly in a tab.
  """
  def csp(cdn_hosts) do
    cdns = Enum.map_join(cdn_hosts, " ", &("https://" <> &1))

    [
      "default-src 'none'",
      "script-src 'unsafe-inline' 'unsafe-eval' #{cdns}",
      "style-src 'unsafe-inline' #{cdns} https://fonts.googleapis.com",
      "font-src data: #{cdns} https://fonts.gstatic.com",
      "img-src data: blob: #{cdns}",
      "media-src data: blob:",
      "connect-src 'none'",
      "form-action 'none'",
      "base-uri 'none'",
      "frame-ancestors #{app_origin()}",
      "sandbox #{@sandbox}"
    ]
    |> Enum.map_join("; ", &String.trim/1)
  end

  @doc """
  Adds the bridge script before the last `</body>`, or at the end when there
  is none. The stored HTML is never changed.
  """
  def inject_bridge(html) do
    origin = Jason.encode!(app_origin(), escape: :html_safe)

    script =
      ~s(<script data-sideboard-bridge>) <>
        String.replace(@bridge, "__APP_ORIGIN__", origin) <> "</script>"

    case :binary.matches(html, ["</body>", "</BODY>", "</Body>"]) do
      [] ->
        html <> script

      matches ->
        {at, _len} = List.last(matches)
        binary_part(html, 0, at) <> script <> binary_part(html, at, byte_size(html) - at)
    end
  end
end
