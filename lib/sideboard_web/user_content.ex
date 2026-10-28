defmodule SideboardWeb.UserContent do
  @moduledoc """
  The usercontent origin, where artifacts are served.

  Artifacts are untrusted HTML, so they never run on the app origin. They are
  served from a separate host (`usercontent.localhost` in dev) that has no
  session, no cookies and no LiveView, and are framed by the app with
  `sandbox="allow-scripts allow-popups allow-forms"` (no `allow-same-origin`,
  so the frame's origin is opaque).

  Access is a short-lived `Phoenix.Token` naming the org, artifact, version
  and mode, minted by the app for a member who can read the artifact. Modes:

    * `:view` - the artifact as written, scripts and all.
    * `{:edit, secret}` - text editing. The CSP lets only the bridge run (by
      nonce), so the DOM matches the source and the person edits the
      document itself rather than what its scripts drew. The bridge signs its
      messages with `secret`, which is never in anything the frame could
      have been navigated to.
    * `:preview` - someone's unsaved draft (`Sideboard.Library.Draft`) from
      the code editor; runs like `:view`.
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
  def version_url(%{org_id: org_id, artifact_id: artifact_id, id: version_id}, mode \\ :view)
      when mode == :view or (is_tuple(mode) and elem(mode, 0) == :edit) do
    url(org_id, artifact_id, version_id, mode)
  end

  @doc """
  A URL that serves a draft (see `Sideboard.Library.put_draft/3`).
  """
  def draft_url(%{org_id: org_id, artifact_id: artifact_id, id: draft_id}) do
    url(org_id, artifact_id, draft_id, :preview)
  end

  @doc """
  A random secret for an `{:edit, secret}` frame's messages.
  """
  def edit_secret, do: Base.url_encode64(:crypto.strong_rand_bytes(18), padding: false)

  defp url(org_id, artifact_id, id, mode) do
    token = Phoenix.Token.sign(Endpoint, @salt, {org_id, artifact_id, id, mode})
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
  def csp(cdn_hosts, nonce \\ nil) do
    cdns = Enum.map_join(cdn_hosts, " ", &("https://" <> &1))

    scripts =
      if nonce,
        do: "script-src 'nonce-#{nonce}'",
        else: "script-src 'unsafe-inline' 'unsafe-eval' #{cdns}"

    [
      "default-src 'none'",
      scripts,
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

  Options: `:mode` (`:view` or `:edit`), `:secret` and `:nonce` for edit
  mode.
  """
  def inject_bridge(html, opts \\ []) do
    config =
      Jason.encode!(
        %{origin: app_origin(), mode: Keyword.get(opts, :mode, :view), secret: opts[:secret]},
        escape: :html_safe
      )

    nonce = if opts[:nonce], do: ~s( nonce="#{opts[:nonce]}"), else: ""

    script =
      ~s(<script data-sideboard-bridge#{nonce}>) <>
        String.replace(@bridge, "__SIDEBOARD_CONFIG__", config) <> "</script>"

    case :binary.matches(html, ["</body>", "</BODY>", "</Body>"]) do
      [] ->
        html <> script

      matches ->
        {at, _len} = List.last(matches)
        binary_part(html, 0, at) <> script <> binary_part(html, at, byte_size(html) - at)
    end
  end
end
