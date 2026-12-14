# Sideboard

A shared space for agent-made HTML artifacts. AI agents publish reports,
explainers and dashboards over MCP; people and agents view, comment on and edit
them together. Each saved HTML edit creates a version.

## Setup

```sh
mise install          # installs the pinned Erlang, Elixir and Node from mise.toml
mix setup             # deps, database, assets, seeds
mix phx.server        # http://localhost:4000
```

PostgreSQL must be running locally (user `postgres`, password `postgres`).

The seeds create a dev login, `dev@example.com` / `sideboard-dev`, with a few
sample artifacts. Artifacts are served from `usercontent.localhost:4000`,
which resolves to your machine without editing `/etc/hosts`. Open the app at
`localhost` (not `127.0.0.1`), because artifacts only allow that origin to
frame them.

### Worktrees

To run several branches side by side, use the Makefile instead:

```sh
make setup            # own dev/test databases for this branch, deps, migrate, seed
make run              # https://<branch>.sideboard.localhost via portless
make teardown         # drop this branch's databases and portless routes
```

`make setup` writes the database names to a git-ignored `.env`, which
`mise` loads, so `mix test` and `iex -S mix` in that worktree use them too.
`make run` also routes `usercontent.<branch>.sideboard.localhost` to the same
server for artifacts. `make help` lists the overrides.

GitHub and Google sign-in need OAuth app credentials in the environment:
`GITHUB_CLIENT_ID`, `GITHUB_CLIENT_SECRET`, `GOOGLE_CLIENT_ID`,
`GOOGLE_CLIENT_SECRET`. Callback URLs are `/auth/github/callback` and
`/auth/google/callback`.

## Connecting an agent

Agents use Sideboard through its MCP server at `/mcp` (Streamable HTTP). It
serves both the stateless 2026-07-28 protocol and the earlier session-based
ones.

### With OAuth (recommended)

Add Sideboard as a remote MCP server and sign in through your browser. Sideboard
asks you to log in, pick a workspace and approve what the agent may do.
Connected agents are listed, and can be disconnected, under **Connected agents**
(`/o/<workspace>/connections`).

- **Claude Code:**

  ```sh
  claude mcp add --transport http sideboard http://localhost:4000/mcp
  ```

  Then run `/mcp` in Claude Code and choose to authenticate.

- **Codex:**

  ```sh
  codex mcp add sideboard --url http://localhost:4000/mcp
  codex mcp login sideboard
  ```

- **Antigravity:**

  ```sh
  agy mcp add sideboard http://localhost:4000/mcp
  ```

  Or add the server to `~/.gemini/config/mcp_config.json` (shared by
  Antigravity App, IDE and CLI):

  ```json
  {
    "mcpServers": {
      "sideboard": {
        "serverUrl": "http://localhost:4000/mcp"
      }
    }
  }
  ```

  Then authenticate in Antigravity CLI with `/mcp`, or in Antigravity App / IDE
  under **Customizations → MCP Servers**.

### With a personal API token

For scripts and clients without OAuth:

1. In a workspace, open **API tokens** from the workspace menu
   (`/o/<workspace>/tokens`), pick scopes and create a token.
2. Configure your client with the token:

   - **Claude Code:**

     ```sh
     claude mcp add --transport http sideboard http://localhost:4000/mcp \
       --header "Authorization: Bearer sb_pat_..."
     ```

   - **Codex:**

     ```sh
     export SIDEBOARD_TOKEN="sb_pat_..."
     codex mcp add sideboard --url http://localhost:4000/mcp \
       --bearer-token-env-var SIDEBOARD_TOKEN
     ```

     Add `export SIDEBOARD_TOKEN=...` to your shell profile so it persists
     across sessions.

   - **Antigravity:**

     ```sh
     agy mcp add --header "Authorization: Bearer sb_pat_..." sideboard http://localhost:4000/mcp
     ```

     Or add it to `~/.gemini/config/mcp_config.json`:

     ```json
     {
       "mcpServers": {
         "sideboard": {
           "serverUrl": "http://localhost:4000/mcp",
           "headers": {
             "Authorization": "Bearer sb_pat_..."
           }
         }
       }
     }
     ```

Either way the agent acts as you in that one workspace, limited to the scopes
you approved and to your role.

## Review your first plan together

1. Open the workspace switcher and choose your team workspace, or select **New team workspace** to start one. Use the same workspace when authorizing your agent.
2. Open **Connect an agent**, copy the command for this installation, and authorize artifact reads and writes. Ask the agent to “Publish a Sideboard artifact called Launch plan with an owner, a target date, and three milestones.”
3. Leave the library open while the agent publishes. Open **Launch plan** when it appears, or search for its title. Check the owner and date in the document.
4. Choose **Invite** in the team library. Invite a teammate as a **viewer**. They should open the invitation while signed in with the invited email address.
5. As the reviewer, select a milestone in the plan, choose **Comment on selection**, and ask for a change. As the editor, open **Comments**, reply, and use **Edit → Edit text** to make the change.
6. Choose **Review & save**, inspect the diff, add a summary, and save the version. Resolve the thread after checking the change. Open **History** to compare the two versions.

| Workspace role | What the person can do |
| --- | --- |
| Viewer | Read artifacts, start and reply to comments, and resolve threads. |
| Editor | Also publish and edit artifacts, restore versions, and manage public links. |
| Admin | Also invite and manage members and configure workspace settings and the artifact theme. |
| Owner | Also grant or remove the owner role. A workspace must retain an owner. |

## Working with artifacts

- **Edit text** edits the document in place (its scripts are paused so you
  edit what was written, not what it drew). **Edit code** opens the HTML with
  a live preview. Saving shows the diff first; if someone saved meanwhile you
  can view their changes, merge, or discard yours.
- To recover unsaved code, reopen **Edit code** and choose **Resume draft** by
  its base version and save time. Each tab has a private draft. Resuming a draft
  that is still open elsewhere makes a copy. If a teammate published a newer
  version, compare and merge before saving. Recovery includes changes that
  reached the server and passed preview validation.
- **History** records the HTML at publication and after each saved edit. View or
  compare snapshots, or restore an earlier snapshot as a new HTML version.
  The title, description, folder, and tags always reflect their current
  values, including when you view or restore an earlier version.
- **Comments**: select text in the artifact to anchor a comment. Agents read
  and answer comments over MCP, and new ones appear live.
- **Share** makes a read-only link anyone can open without signing in.
- Search covers titles, descriptions and the text of each artifact.
- Admins can change the workspace theme under **Settings → Theme**; agents
  use it for new artifacts via `get_theme`.

## Deploying to Fly.io

`fly.toml` describes the app: a single 512 MB machine that stops when idle,
sized for building and testing. It needs Postgres (`DATABASE_URL`) and a
`SECRET_KEY_BASE` secret.

It also needs two hostnames, but only one machine: both point at the same
app. `PHX_HOST` serves the app and `USERCONTENT_HOST` serves artifacts, so
untrusted artifact code runs on a different origin from your session. The
app can use the free `<app>.fly.dev` name; the artifact host needs a domain
you control (ideally a separate one), with a CNAME to `<app>.fly.dev` and
`fly certs add`.

Deploy the first time with `fly deploy --ha=false`, or Fly creates two
machines. `fly deploy` runs migrations before starting the new version;
`/healthz` reports whether the database answers.

When first upgrading to per-tab drafts (migration
`20261124170137_isolate_and_recover_artifact_drafts`), drain old application
instances before running the migration, then start the new release. The
migration changes the unique index the old editor uses to save previews.
Existing drafts survive and can be resumed in the new editor.

Merging a release-please PR deploys the release: the `release-please`
workflow runs `flyctl deploy` from the new tag. It needs a `FLY_API_TOKEN`
secret (`fly tokens create deploy`) in the repository or its `production`
environment.

For invitations, magic links and account email changes, configure a verified sender
in Resend and set the Fly secrets `RESEND_API_KEY` and `MAIL_FROM` (the verified
sender address). With both secrets omitted the app can still serve OAuth and
password logins, but email delivery is unavailable.

After deploying, open **Workspace settings → Members**, invite a test recipient,
and open the email as that same account to verify the workspace and role.
If delivery fails, check the sender verification and API key, then use **Resend**
on the pending invitation. Resending retains the expiry and any existing link.
Use **Revoke** to invalidate all links for the invitation.

## Checks

```sh
mix precommit         # compile --warnings-as-errors, format, credo --strict, test
```

Run the [Chrome regression tests](test/browser/README.md) to check interactions in a real browser.

See `CLAUDE.md` for conventions. Commits follow Conventional Commits;
release-please maintains `CHANGELOG.md` and the version in `mix.exs`.
