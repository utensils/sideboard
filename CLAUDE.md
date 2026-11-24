# Sideboard — conventions and decisions

Sideboard is a multi-tenant Phoenix app where AI agents publish self-contained
HTML artifacts over MCP, and people and agents view, comment on and edit them
together. The phased plan lives in the PR history; this file records the rules
we have settled on. Phoenix/Elixir coding guidelines from the generator are in
`AGENTS.md` and apply here too, except where this file says otherwise.

## Workflow

- Tool versions are pinned in `mise.toml`; run `mise install` first. CI reads the
  same file via `jdx/mise-action`. The exceptions are the `Dockerfile`
  `ELIXIR_VERSION`/`OTP_VERSION` and `NODE_IMAGE` args (Docker can't read
  `mise.toml`): bump them in the same commit as `mise.toml`, and make sure the
  image tags exist.
- Node is only for `npm ci` of the editor packages in `assets/package.json`
  (run by `mix assets.setup`); esbuild and tailwind stay on their Elixir
  wrappers. Pin exact npm versions.
- Before finishing any change run `mix precommit` (compile with warnings as
  errors, unused-deps check, format, `credo --strict`, tests).
- **Commit messages follow Conventional Commits** (`feat:`, `fix:`, `chore:`,
  `docs:`, `test:`, `refactor:`, `ci:`; `!` or `BREAKING CHANGE:` for breaking
  changes). release-please derives versions and `CHANGELOG.md` from them, and
  bumps `mix.exs` (release type `elixir`).
- release-please PRs opened with the default `GITHUB_TOKEN` do not trigger CI.
  If we want CI on release PRs, switch the workflow to a PAT or GitHub App token.
- Merging a release-please PR deploys to Fly: the `deploy` job in
  `release-please.yml` runs when `release_created` is true (not `on: release`,
  which `GITHUB_TOKEN`-created releases don't trigger). Needs `FLY_API_TOKEN`.

## Credo

- `.credo.exs` runs in strict mode. Fix findings rather than disabling checks.
- Exceptions: none so far. Add any here with the reason.

## Tenancy and authorization

- The organization is the tenant. Every tenant table has an `org_id`, and every
  context function takes a `%Sideboard.Accounts.Scope{}` first and filters by
  `scope.org.id`. Never fetch tenant data by id alone.
- Look records up with the org in the query (`Repo.get_by(X, id: id, org_id: ...)`)
  and return `{:error, :not_found}` for other orgs' ids, so their existence is
  not leaked.
- `Sideboard.Policy.authorize(scope, action)` is the only place permissions are
  decided. Actions: `:read`, `:comment`, `:write`, `:manage_members`,
  `:manage_org`, `:delete_org`. Humans are gated by role; agents by role ∩
  granted OAuth scopes (`artifacts:read`, `artifacts:write`, `comments:write`).
- Roles: viewers can read and comment; editors also write artifacts; admins also
  manage members and settings; owners also manage owners and delete the org.
  Only owners can grant or remove the owner role, and an org keeps ≥ 1 owner.
- Every context gets cross-org tests using `Sideboard.Tenancy.assert_cross_org_denied/1`
  (see `test/support/tenancy.ex`) and the fixtures in `Sideboard.OrgsFixtures`.

## Accounts

- `mix phx.gen.auth` (magic link + optional password) plus Ueberauth GitHub and
  Google. Signup, by any route, creates a personal workspace with the user as owner.
- Third-party logins link to an existing user only by a **verified** email. For
  GitHub we read `/user/emails` and trust only the verified primary address.
  Linking to an unconfirmed account wipes its password and sessions, to stop
  pre-registration account takeover.
- Org selection lives in the URL (`/o/:org_slug/...`), resolved by
  `SideboardWeb.OrgHooks`. `users.last_org_id` remembers where `/` sends you.

## Architecture decisions

- OAuth authorization server for MCP: hand-rolled (not Boruta), built to MCP
  spec 2026-07-28: CIMD first, DCR as a deprecated fallback, PKCE S256 only,
  RFC 8707 audience-bound opaque tokens, RFC 9207 `iss`.
- MCP server: `anubis_mcp` (LGPL-3.0, used unmodified as a dependency) behind
  our own Origin and bearer-auth plugs; `conn.assigns.current_scope` flows into
  tool handlers through `frame.assigns`.
- Artifact HTML is stored in Postgres (`artifact_versions.html`, 5 MB cap) with
  its visible text in `text_content`. No Tigris until something needs object
  storage.
- Versions are immutable. Every write takes `base_version` and is a
  compare-and-swap inside a transaction (`SELECT … FOR UPDATE`); mismatches
  return a conflict. Metadata writes also check and advance `metadata_revision`
  under the artifact lock. Both checks apply to people and agents.
- Artifacts are served from a separate origin (`usercontent.localhost` in dev)
  inside a sandboxed iframe without `allow-same-origin`, using short-lived
  signed tokens rather than cookies.

## Artifact serving

- `SideboardWeb.Plugs.UserContentDispatch` is the **first** plug in the
  Endpoint. Keep it above `Plug.Static`, the live reloader and the request
  logger: anything below it would add cookies or inject app scripts into
  artifacts. Build artifact URLs only with `SideboardWeb.UserContent.version_url/2`.
- Tokens are `Phoenix.Token`s (salt `"usercontent"`, 10 minutes) naming org,
  artifact, version and mode. `Library.get_version_by_capability/3` is the one
  lookup without a `%Scope{}`; it still requires all three ids to agree.
- Phoenix dispatches sockets before any Endpoint plug, so the LiveView socket
  is kept off the usercontent host by `check_origin` (app host only, in dev
  too) and by cookies being host-only. Never set a cookie `domain`.
- The CSP allows inline and `eval` scripts plus the org's CDN allowlist, and
  closes `connect-src`, `form-action` and image hosts so artifacts can't send
  data out. It also carries the `sandbox` directive, so opening an artifact URL
  directly is as isolated as the iframe.
- The bridge (`priv/usercontent/bridge.js`) is injected at serve time and never
  stored. The parent trusts messages by `event.source` (the frame's origin is
  the opaque `"null"`), sends only harmless data down with target `"*"`.
  In view mode the artifact's own scripts share that window and can post
  anything, so view-mode messages (scroll, selection, anchors found) may only
  ever be suggestions. Anything that changes data needs edit mode.
- Token modes: `:view`; `{:edit, secret}` (text editing: CSP `script-src
  'nonce-…'` so only the bridge runs, and the bridge signs messages with the
  secret, which is never in a URL the frame can navigate to); `:preview`
  (a `Library.Draft`, the code editor's unsaved HTML, served like `:view`).
  Never render draft or artifact HTML into the app page (`srcdoc` included).

## Editing, comments and presence

- `ArtifactLive.Show` edits from a `base_version` and saves through
  `Library.create_version/4`. A version landing mid-edit sets `@conflict`
  and never reloads the editor; the person views, merges (CodeMirror merge
  view) or discards. Text saves keep the author's doctype spelling.
- Big documents never go through LiveView assigns that render: the code
  editor fetches its document with a `pushEvent` reply.
- Comment anchors are a CSS selector plus a quote; the bridge highlights them
  with the CSS Custom Highlight API (never mutating the artifact DOM) and
  reports which it still finds.
- `SideboardWeb.Presence` holds people (tracked by their LiveView) and agents
  (tracked by `Sideboard.AgentPresence` on each MCP tool call, 2-minute
  expiry) under `"user:<id>"` / `"agent:<id>"`. Tools touch it on success
  only: reads `:reading`, writes (via `Reply.write_result/3`) `:editing`,
  comments `:commenting`.

## Search, sharing and themes

- `artifacts.search_vector` is maintained by a Postgres trigger (title A,
  description B, current text C; English stems plus `simple` words so
  stopwords match). Don't compute it in Elixir. Search terms are reduced to
  letters and digits before reaching `to_tsquery`. `ts_headline` snippets use
  private-use marker characters and are rendered as text segments, never HTML.
- Share links (`/s/:token`) are capabilities: `Library.get_shared_artifact/1`
  is the one artifact lookup by token alone. Unsharing forgets the token, and
  open share pages re-check it on every change.
- Theme tokens are a fixed set (the design guide documents it); workspaces
  store only overrides. Values go into CSS, so `Themes.validate/1` allows hex
  colors and a narrow character set only. Admins edit them.

## Deployment

- Fly.io: `fly.toml`, release command `/app/bin/migrate`, health check
  `/healthz` (`SideboardWeb.Plugs.Health`, right after
  `UserContentDispatch`, excluded from `force_ssl`). `rel/env.sh.eex`
  clusters machines over Fly's private network so Presence spans them.
  `USERCONTENT_HOST` (and `PHX_HOST`, unless it's `*.fly.dev`) needs
  `fly certs add`. Two hostnames, one machine. While we build and test, keep
  it to a single 512 MB machine that scales to zero (`fly deploy --ha=false`).

## MCP

- `SideboardMCP.Server` (anubis_mcp) is mounted at `/mcp` behind
  `McpOriginCheck` (no `Origin` or the app origin only) and `McpBearerAuth`.
  The `:mcp` pipeline has no session, CSRF or browser headers; keep it that way.
- Don't use anubis's component `:scopes` option or its auth config: we
  authenticate in our plug, so anubis sees no claims. Every tool starts with
  `SideboardMCP.Reply.authorized(frame, action, fn scope -> ... end)`.
- Tool arguments arrive validated with **atom keys** (nested ones too).
- Results go through `SideboardMCP.Reply` (`structuredContent` plus a JSON text
  mirror; failures set `isError` with an `error` code) and records through
  `SideboardMCP.Present`. Don't declare `output_schema`.
- Writes report outcomes with `Reply.write_result/3`, which turns conflicts
  into `version_conflict` (with `changes_since` and `diff_summary`) and failed
  edits into `edit_failed`. Content changes go through `Library`'s locked
  `write_version` path; never read-modify-write outside it.
- Personal API tokens (`sb_pat_…`) are stored as SHA-256 hashes, bound to one
  org, and resolve the owner's role from the *current* membership on every
  request. Each token has its own `Agent`; `Sideboard.Agents.label/1` is the
  one place that formats "Claude (Sean's)".
- OAuth access tokens (`sb_at_…`) are accepted alongside PATs; `McpBearerAuth`
  dispatches on the prefix. For OAuth tokens only, `McpScopeCheck` answers a
  `tools/call` lacking the tool's scope with HTTP 403 `insufficient_scope` so
  clients can step up; PATs and role failures stay tool errors. Every tool
  defines `required_action/0` and authorizes with it; `SideboardMCP.tool_action/1`
  reads it, so the two can't drift.
- MCP tests can't be `async`: tool handlers run in anubis-supervised
  processes outside the test's `$callers`, so the sandbox must be shared. Use
  `SideboardMCP.TestClient`.
- The design guide lives in `priv/design_guide.md` and must only reference
  theme tokens that `Sideboard.Themes` defines (a test checks this).

## OAuth

- `Sideboard.OAuth` is the authorization server; the issuer is the app origin.
  Clients are public only (no secrets, `token_endpoint_auth_method: none`).
  A `client_id` starting with `https://` is a Client ID Metadata Document;
  anything else must be a DCR client (`sb_dcr_…`, deprecated fallback).
- CIMD fetches go through `Sideboard.OAuth.CIMD` only: resolve with
  `Network.resolve_public/1` (every address must be public), connect to that
  pinned IP with `connect_options: [hostname: host]`, no redirects, 5 s, 8 KB.
  Cache from `Cache-Control`, clamped to 5 min–24 h; never cache failures. Tests
  stub HTTP with `Req.Test` and DNS with `Sideboard.TestResolver`.
- Redirect URIs must be HTTPS or loopback HTTP and match exactly, except
  loopback ports. Client or redirect URI errors render our page and never
  redirect; all other authorize errors redirect with `state` and `iss`.
- `resource` is required on authorize and code exchange and must equal
  `OAuth.canonical_resource/0`; tokens store it and `/mcp` re-checks it.
- Codes last 60 s; access tokens 1 h; refresh tokens 30 d and rotate on every
  use. Tokens from one authorization share a `family_id`: replaying a used code
  or refresh token revokes the family, not the whole grant, so the same client
  signed in elsewhere keeps working. Code exchange and refresh lock their row
  (`FOR UPDATE`) and return errors without rolling back, to keep revocations.
- One `Grant` and one `Agent` per (org, user, client), upserted on
  re-authorization. Grants are created at code exchange, not consent.
  Disconnecting revokes the grant and all its tokens.
- The consent POST re-validates the whole request from its params; never trust
  hidden fields. Show the client's verified host (CIMD) or say it's
  self-registered (DCR), the redirect host, and a warning for loopback
  redirects. Never render `logo_uri` or link `client_uri`.

## UI

- daisyUI components and themes are used throughout (this overrides the
  generator's `AGENTS.md` advice to avoid daisyUI). Light and dark themes.
- Always escape user and agent supplied text in the app UI (HEEx does this; never
  use `raw/1` on titles, descriptions or comments).
