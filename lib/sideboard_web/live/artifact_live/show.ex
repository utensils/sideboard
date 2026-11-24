defmodule SideboardWeb.ArtifactLive.Show do
  @moduledoc """
  One artifact: the live frame, editing (text and code modes), history with
  diffs and restore, anchored comments, and who else is here.

  Editing starts from a `base_version` and saves through
  `Library.create_version/4` like any other write, so if someone (or an
  agent) saves first the save is refused with a conflict and the person
  chooses how to continue; nothing is overwritten silently.
  """
  use SideboardWeb, :live_view

  import SideboardWeb.ArtifactComponents
  import SideboardWeb.CommentComponents

  alias Sideboard.{Discussions, Library, Orgs, Policy}
  alias SideboardWeb.{Presence, UserContent}

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app
      flash={@flash}
      current_scope={@current_scope}
      user_orgs={@user_orgs}
      active={:library}
      compact
    >
      <header
        :if={@mode == :view}
        class="flex flex-wrap items-center gap-x-4 gap-y-3 px-4 sm:px-6 py-3.5 bg-base-100 border-b border-base-300"
      >
        <div class="flex-1 min-w-[16rem] space-y-1">
          <nav
            aria-label="Breadcrumb"
            class="flex items-center gap-1.5 text-[13px] text-base-content/60"
          >
            <.link navigate={~p"/o/#{@org_slug}"} class="hover:text-base-content">
              {@current_scope.org.name}
            </.link>
            <%= if @artifact.folder do %>
              <span>/</span>
              <.link
                navigate={~p"/o/#{@org_slug}?#{[folder: @artifact.folder.id]}"}
                class="hover:text-base-content"
              >
                {@artifact.folder.name}
              </.link>
            <% end %>
          </nav>
          <div class="flex flex-wrap items-center gap-x-3 gap-y-1">
            <h1 id="artifact-title" class="font-display text-2xl font-bold tracking-tight">
              {@artifact.title}
            </h1>
            <span
              id="artifact-version"
              class="inline-flex items-center gap-1.5 text-[13px] text-base-content/60"
            >
              <.icon name="hero-clock-micro" class="size-3.5" />
              v{@artifact.current_version_number} · updated {time_ago(@artifact.updated_at)}
            </span>
          </div>
          <p
            :if={@artifact.description}
            id="artifact-description"
            class="text-sm text-base-content/65 line-clamp-2"
          >
            {@artifact.description}
          </p>
          <.tag_list tags={@artifact.tags} org_slug={@org_slug} />
        </div>

        <div class="flex flex-wrap items-center gap-2">
          <.presence_list present={@present} />
          <div class="w-px h-6 bg-base-300 mx-1 hidden sm:block" />
          <button
            :if={@anchor && @panel != :comments && @can_comment}
            id="comment-selection"
            class="btn btn-sm btn-accent"
            phx-click="toggle_panel"
            phx-value-panel="comments"
          >
            <.icon name="hero-chat-bubble-bottom-center-text-micro" class="size-4" />
            Comment on selection
          </button>
          <div class="sb-segmented">
            <button
              id="toggle-comments"
              class={@panel == :comments && "sb-on"}
              phx-click="toggle_panel"
              phx-value-panel="comments"
            >
              <.icon name="hero-chat-bubble-left-right-micro" class="size-4" /> Comments
              <span
                :if={@open_count > 0}
                id="open-count"
                class="rounded-full bg-highlight-soft text-highlight-ink px-1.5 text-[11px] leading-[18px]"
              >
                {@open_count}
              </span>
            </button>
            <button
              id="toggle-history"
              class={@panel == :history && "sb-on"}
              phx-click="toggle_panel"
              phx-value-panel="history"
            >
              <.icon name="hero-clock-micro" class="size-4" /> History
            </button>
          </div>
          <div :if={@can_write} class="dropdown dropdown-end">
            <div tabindex="0" role="button" class="btn btn-sm btn-outline">
              <.icon name="hero-pencil-micro" class="size-4" /> Edit
              <.icon name="hero-chevron-down-micro" class="size-4 -mr-1 opacity-60" />
            </div>
            <ul
              tabindex="0"
              class="dropdown-content menu bg-base-100 rounded-box z-30 mt-2 w-64 p-2 shadow-xl border border-base-300"
            >
              <li>
                <button id="edit-text" phx-click="edit" phx-value-mode="text" class="items-start">
                  <.icon name="hero-pencil" class="size-4 mt-0.5" />
                  <span>
                    <span class="block font-semibold">Edit text</span>
                    <span class="block text-xs opacity-60">Type straight into the document</span>
                  </span>
                </button>
              </li>
              <li>
                <button id="edit-code" phx-click="edit" phx-value-mode="code" class="items-start">
                  <.icon name="hero-code-bracket" class="size-4 mt-0.5" />
                  <span>
                    <span class="block font-semibold">Edit code</span>
                    <span class="block text-xs opacity-60">Change the HTML with a live preview</span>
                  </span>
                </button>
              </li>
            </ul>
          </div>
          <button
            :if={@can_write}
            id="open-share"
            class={[
              "btn btn-sm",
              if(@artifact.visibility == :public_link,
                do: "btn-success btn-soft",
                else: "btn-primary"
              )
            ]}
            phx-click="share_dialog"
          >
            <.icon name="hero-link-micro" class="size-4" />
            {if @artifact.visibility == :public_link, do: "Shared", else: "Share"}
          </button>
          <a
            href={@frame_url}
            target="_blank"
            rel="noopener noreferrer"
            class="btn btn-sm btn-ghost btn-square"
            id="open-artifact"
            aria-label="Open in a new tab"
            title="Open in a new tab"
          >
            <.icon name="hero-arrow-top-right-on-square-micro" class="size-4" />
          </a>
        </div>
      </header>

      <header
        :if={@mode != :view}
        class="flex flex-wrap items-center gap-x-4 gap-y-2 px-4 sm:px-6 py-3 bg-primary text-primary-content"
      >
        <.icon
          name={if @mode == :text, do: "hero-pencil", else: "hero-code-bracket"}
          class="size-5 shrink-0"
        />
        <div class="flex-1 min-w-[16rem] text-sm leading-snug">
          <p>
            <span id="editing-badge" class="font-semibold">
              {if @mode == :text, do: "Editing text", else: "Editing code"} · from v{@base_version}
            </span>
            <span class="opacity-80">in {@artifact.title}</span>
          </p>
          <p class="opacity-75">
            {if @mode == :text,
              do: "Click into the document to type.",
              else: "The preview updates as you type."} Saving adds v{@base_version + 1}; nothing is overwritten.
          </p>
        </div>
        <.presence_list present={@present} />
        <button
          id="discard-edit"
          class="btn btn-sm btn-ghost text-primary-content hover:bg-primary-content/15 border-primary-content/30"
          phx-click="discard"
          data-confirm={@dirty && "Discard your changes?"}
        >
          Cancel
        </button>
        <button
          id="save-edit"
          class="btn btn-sm bg-primary-content text-primary border-0 hover:bg-primary-content/90 disabled:bg-primary-content/40 disabled:text-primary"
          phx-click="review"
          disabled={!@dirty}
        >
          Review &amp; save
        </button>
      </header>

      <section
        :if={@mode == :code && !@dirty && @has_saved_drafts}
        id="draft-recovery"
        aria-label="Saved drafts"
        class="mx-4 sm:mx-6 mt-4 rounded-xl border border-base-300 bg-base-100 p-4"
      >
        <h2 class="text-sm font-semibold">Your saved drafts</h2>
        <ul id="saved-drafts" phx-update="stream" class="mt-2 space-y-1">
          <li
            :for={{id, draft} <- @streams.saved_drafts}
            id={id}
            class="flex items-center gap-3 text-sm"
          >
            <span class="flex-1">
              {if draft.base_version,
                do: "From v#{draft.base_version}",
                else: "Original version unknown"} ·
              <time datetime={DateTime.to_iso8601(draft.updated_at)}>
                {Calendar.strftime(draft.updated_at, "%Y-%m-%d %H:%M:%S UTC")}
              </time>
            </span>
            <button
              id={"resume-draft-#{draft.id}"}
              class="btn btn-sm btn-outline"
              phx-click="resume_draft"
              phx-value-id={draft.id}
            >
              Resume draft
            </button>
          </li>
        </ul>
      </section>

      <div
        :if={@conflict}
        id="conflict-alert"
        role="alert"
        class="mx-4 sm:mx-6 mt-4 flex flex-wrap items-start gap-3 rounded-2xl border border-secondary/30 bg-agent-soft p-4"
      >
        <.icon name="hero-arrows-right-left" class="size-5 mt-0.5 text-agent-ink" />
        <div class="flex-1 min-w-[16rem] text-sm">
          <p class="font-semibold">
            This artifact changed while you were editing (v{@conflict.base_version} → v{@conflict.current_version}).
          </p>
          <ul class="mt-1 space-y-0.5">
            <li :for={v <- @conflict.changes_since}>
              v{v.number} by {author_label(v.author_user, v.author_agent)}<span :if={v.change_summary}>: “{v.change_summary}”</span>
            </li>
          </ul>
          <p class="mt-1 text-base-content/70">Your changes are safe until you choose what to do.</p>
        </div>
        <div class="flex flex-wrap gap-2">
          <button
            id="conflict-diff"
            class="btn btn-sm btn-outline bg-base-100"
            phx-click="conflict_diff"
          >
            See their changes
          </button>
          <button id="conflict-merge" class="btn btn-sm btn-primary" phx-click="conflict_merge">
            Merge side by side
          </button>
          <button
            id="conflict-discard"
            class="btn btn-sm btn-ghost text-error"
            phx-click="discard"
            data-confirm="Discard your changes and load the latest version?"
          >
            Discard mine
          </button>
        </div>
      </div>

      <div
        :if={@viewing}
        id="viewing-old"
        role="status"
        class="mx-4 sm:mx-6 mt-4 flex flex-wrap items-center gap-3 rounded-xl bg-primary/10 text-sm px-4 py-2.5"
      >
        <.icon name="hero-clock" class="size-5 text-primary" />
        <span class="flex-1">
          Viewing v{@viewing} — the current version is v{@artifact.current_version_number}.
        </span>
        <button id="back-to-current" class="btn btn-xs btn-primary" phx-click="view_version">
          Back to current
        </button>
      </div>

      <div class="flex-1 flex flex-col lg:flex-row min-h-0">
        <section aria-label="Artifact" class="flex-1 min-w-0 p-3 sm:p-6">
          <div :if={@mode == :code} class="grid grid-cols-1 xl:grid-cols-2 gap-4">
            <div
              id={"code-editor-#{@editor_key}"}
              phx-hook="CodeEditor"
              phx-update="ignore"
              class="h-[calc(100dvh-10rem)] min-h-[28rem] overflow-auto rounded-box border border-base-300 bg-base-100 text-sm"
            >
              <div class="p-4 text-base-content/60">Loading editor…</div>
            </div>
            <.artifact_frame
              id="artifact-frame"
              src={@frame_url}
              title={"Preview of #{@artifact.title}"}
              class="h-[calc(100dvh-10rem)] min-h-[28rem] rounded-box border border-base-300 overflow-hidden shadow-sm"
            />
          </div>
          <.artifact_frame
            :if={@mode != :code}
            id="artifact-frame"
            src={@frame_url}
            title={@artifact.title}
            secret={@edit_secret}
            class={[
              "h-[calc(100dvh-12rem)] min-h-[28rem] rounded-box overflow-hidden",
              if(@mode == :text,
                do: "ring-2 ring-primary outline-4 outline-primary/15",
                else: "border border-base-300 shadow-[0_18px_40px_-24px_rgb(25_26_44/0.3)]"
              )
            ]}
          />
        </section>

        <aside
          :if={@panel && @mode == :view}
          id="side-panel"
          class="lg:w-[380px] shrink-0 border-t lg:border-t-0 lg:border-l border-base-300 bg-base-100/60 p-4 flex flex-col gap-4 lg:h-[calc(100dvh-9rem)] lg:sticky lg:top-0"
        >
          <div class="flex items-center gap-2">
            <div class="sb-segmented flex-1">
              <button
                class={["flex-1 justify-center", @panel == :comments && "sb-on"]}
                phx-click={@panel != :comments && "toggle_panel"}
                phx-value-panel="comments"
              >
                Comments
              </button>
              <button
                class={["flex-1 justify-center", @panel == :history && "sb-on"]}
                phx-click={@panel != :history && "toggle_panel"}
                phx-value-panel="history"
              >
                History
              </button>
            </div>
            <button
              class="btn btn-sm btn-ghost btn-square"
              phx-click="toggle_panel"
              phx-value-panel={@panel}
              aria-label="Close panel"
            >
              <.icon name="hero-x-mark-micro" class="size-4" />
            </button>
          </div>

          <.comments_panel
            :if={@panel == :comments}
            threads={@threads}
            status={@comment_status}
            anchor={@anchor}
            found={@found}
            active={@active_comment}
            can_comment={@can_comment}
            form={@comment_form}
            reply_to={@reply_to}
            reply_form={@reply_form}
          />

          <p :if={@panel == :history} id="history-scope" class="text-sm text-base-content/70">
            History records the artifact’s HTML. Restoring a version keeps the current title,
            description, folder, and tags.
          </p>
          <ol :if={@panel == :history} id="history-panel" class="flex-1 min-h-0 overflow-y-auto">
            <li
              :for={{v, i} <- Enum.with_index(@versions)}
              id={"version-#{v.number}"}
              class="relative flex gap-3 pb-4"
            >
              <span
                :if={i < length(@versions) - 1}
                class="absolute left-[15px] top-9 bottom-0 w-0.5 bg-base-300"
                aria-hidden="true"
              />
              <.avatar
                name={author_label(v.author_user, v.author_agent)}
                kind={if v.author_agent, do: :agent, else: :user}
                src={v.author_user && v.author_user.avatar_url}
              />
              <div class={[
                "flex-1 min-w-0 rounded-xl px-3 py-2 -mt-1",
                (@viewing || @artifact.current_version_number) == v.number &&
                  "bg-base-100 ring-1 ring-base-300 shadow-xs"
              ]}>
                <button
                  class="text-left w-full cursor-pointer"
                  phx-click="view_version"
                  phx-value-number={v.number}
                >
                  <span class="flex items-center gap-1.5">
                    <span class="font-semibold">v{v.number}</span>
                    <span
                      :if={v.number == @artifact.current_version_number}
                      class="badge badge-xs badge-soft badge-primary"
                    >
                      current
                    </span>
                    <span class="text-xs text-base-content/60 ml-auto">{time_ago(v.inserted_at)}</span>
                  </span>
                  <span :if={v.change_summary} class="block text-sm mt-0.5">{v.change_summary}</span>
                  <span class="block text-xs text-base-content/60 mt-0.5">
                    {author_label(v.author_user, v.author_agent)} · {source_label(v)}
                  </span>
                </button>
                <div class="flex flex-wrap gap-x-3 gap-y-1 mt-1.5 text-xs font-semibold text-primary">
                  <button
                    :if={v.number > 1}
                    class="cursor-pointer hover:underline"
                    phx-click="diff"
                    phx-value-from={v.number - 1}
                    phx-value-to={v.number}
                  >
                    Changes
                  </button>
                  <button
                    :if={v.number != @artifact.current_version_number}
                    class="cursor-pointer hover:underline"
                    phx-click="diff"
                    phx-value-from={v.number}
                    phx-value-to={@artifact.current_version_number}
                  >
                    Compare to current
                  </button>
                  <button
                    :if={@can_write and v.number != @artifact.current_version_number}
                    id={"restore-#{v.number}"}
                    class="cursor-pointer hover:underline"
                    phx-click="restore"
                    phx-value-number={v.number}
                    data-confirm={"Make v#{v.number} the current version? This adds a new version; nothing is lost."}
                  >
                    Restore
                  </button>
                </div>
              </div>
            </li>
          </ol>
        </aside>
      </div>

      <dialog
        :if={@share_open}
        id="share-dialog"
        class="modal"
        aria-labelledby="share-dialog-title"
        phx-hook="ModalDialog"
        phx-mounted={JS.ignore_attributes("open")}
        data-dismiss="close_share"
      >
        <div class="modal-box max-w-md rounded-3xl p-7">
          <div class="flex items-start gap-3">
            <span class="grid place-items-center size-10 rounded-xl bg-primary/10 text-primary shrink-0">
              <.icon name="hero-link" class="size-5" />
            </span>
            <div>
              <h3 id="share-dialog-title" class="font-display text-xl font-bold">
                Share a read-only link
              </h3>
              <p class="text-sm text-base-content/70 mt-1">
                Anyone with the link can view the current version without signing in. They can't see comments or history.
              </p>
            </div>
          </div>
          <label class="mt-5 flex items-center justify-between gap-3 cursor-pointer rounded-xl border border-base-300 px-4 py-3">
            <span class="text-sm font-semibold">Anyone with the link can view</span>
            <input
              id="share-toggle"
              type="checkbox"
              class="toggle toggle-primary"
              checked={@artifact.visibility == :public_link}
              phx-click="toggle_share"
            />
          </label>
          <div :if={@artifact.visibility == :public_link} class="mt-3 space-y-2">
            <div class="join w-full">
              <input
                id="share-url"
                type="text"
                readonly
                value={url(~p"/s/#{@artifact.share_token}")}
                class="input input-sm join-item w-full font-mono text-xs"
              />
              <button
                class="btn btn-sm btn-primary join-item"
                phx-click={JS.dispatch("sideboard:copy", to: "#share-url")}
              >
                Copy
              </button>
            </div>
            <button
              id="regenerate-share"
              class="btn btn-xs btn-ghost"
              phx-click="regenerate_share"
              data-confirm="Make a new link? The current one will stop working."
            >
              <.icon name="hero-arrow-path-micro" class="size-3.5" /> Make a new link
            </button>
          </div>
          <div class="modal-action">
            <button class="btn btn-sm btn-outline" phx-click="close_share">Done</button>
          </div>
        </div>
        <div class="modal-backdrop bg-neutral/30" phx-click="close_share"></div>
      </dialog>

      <dialog
        :if={@diff}
        id="diff-dialog"
        class="modal"
        aria-labelledby="diff-dialog-title"
        phx-hook="ModalDialog"
        phx-mounted={JS.ignore_attributes("open")}
        data-dismiss="close_diff"
      >
        <div class="modal-box max-w-5xl rounded-3xl">
          <h3 id="diff-dialog-title" class="font-display text-xl font-bold mb-4">{@diff.title}</h3>
          <.line_diff id="diff-lines" hunks={@diff.hunks} />
          <div class="modal-action">
            <button class="btn btn-sm btn-outline" phx-click="close_diff">Close</button>
          </div>
        </div>
        <div class="modal-backdrop bg-neutral/30" phx-click="close_diff"></div>
      </dialog>

      <dialog
        :if={@review}
        id="review-dialog"
        class="modal"
        aria-labelledby="review-dialog-title"
        phx-hook="ModalDialog"
        phx-mounted={JS.ignore_attributes("open")}
        data-dismiss="close_review"
      >
        <div class="modal-box max-w-5xl rounded-3xl">
          <h3 id="review-dialog-title" class="font-display text-xl font-bold">
            Save as v{@base_version + 1}
          </h3>
          <p :if={@mode == :text} class="text-sm text-base-content/70 mt-1">
            Text edits save the document as your browser sees it, so the first save can include small formatting changes as well as yours.
          </p>
          <div class="my-4 max-h-[50vh] overflow-y-auto">
            <.line_diff id="review-diff" hunks={@review.hunks} />
          </div>
          <.form for={@review_form} id="review-form" phx-submit="save">
            <.input
              field={@review_form[:change_summary]}
              label="What changed?"
              placeholder="Optional, but it helps people and agents reading the history"
              maxlength="255"
            />
            <div class="modal-action">
              <button type="button" class="btn btn-sm btn-ghost" phx-click="close_review">
                Keep editing
              </button>
              <button id="confirm-save" class="btn btn-sm btn-primary">Save version</button>
            </div>
          </.form>
        </div>
      </dialog>
    </Layouts.app>
    """
  end

  @impl true
  def mount(%{"slug" => slug}, _session, socket) do
    scope = socket.assigns.current_scope

    case Library.get_artifact_by_slug(scope, slug) do
      {:ok, artifact} ->
        if connected?(socket) do
          Library.subscribe_artifact(scope, artifact.id)
          Phoenix.PubSub.subscribe(Sideboard.PubSub, Presence.topic(artifact.id))

          Presence.track(self(), Presence.topic(artifact.id), "user:#{scope.user.id}", %{
            name: Orgs.display_name(scope.user),
            kind: :user,
            action: :viewing
          })
        end

        {:ok,
         socket
         |> assign(
           org_slug: scope.org.slug,
           can_write: Policy.can?(scope, :write),
           can_comment: Policy.can?(scope, :comment),
           panel: nil,
           versions: [],
           viewing: nil,
           diff: nil,
           share_open: false,
           present: Presence.list_present(artifact.id),
           threads: [],
           comment_status: :open,
           anchor: nil,
           found: nil,
           active_comment: nil,
           reply_to: nil
         )
         |> reset_comment_forms()
         |> reset_editing()
         |> assign_artifact(artifact)
         |> count_open()}

      {:error, _} ->
        {:ok,
         socket
         |> put_flash(:error, "That artifact doesn't exist or you can't see it.")
         |> push_navigate(to: ~p"/o/#{scope.org.slug}")}
    end
  end

  ## Editing

  @impl true
  def handle_event("edit", %{"mode" => mode}, socket) when mode in ["text", "code"] do
    if socket.assigns.can_write do
      {:noreply, start_editing(socket, String.to_existing_atom(mode))}
    else
      {:noreply, put_flash(socket, :error, "You can't edit this artifact.")}
    end
  end

  def handle_event(
        "resume_draft",
        %{"id" => id},
        %{assigns: %{mode: :code, dirty: false}} = socket
      ) do
    %{current_scope: scope, artifact: artifact, draft_session: session} = socket.assigns
    active = Presence.editing_sessions(artifact.id, scope.user.id)

    case Library.resume_draft(scope, artifact.id, id, session, active) do
      {:ok, draft} ->
        base = draft.base_version || artifact.current_version_number

        socket =
          assign(socket,
            base_version: base,
            editor_key: "resume-#{draft.id}",
            draft: draft.html,
            dirty: true,
            frame_url: UserContent.draft_url(draft)
          )

        cond do
          is_nil(draft.base_version) ->
            {:noreply,
             socket
             |> assign(theirs: current_html(scope, artifact, base))
             |> put_flash(
               :info,
               "This older draft has no recorded base version. Compare it to the latest version before saving."
             )}

          base < artifact.current_version_number ->
            {:noreply, new_version(socket, artifact, artifact.current_version_number)}

          draft.comparing ->
            {:noreply, assign(socket, theirs: current_html(scope, artifact, base))}

          true ->
            {:noreply, socket}
        end

      {:error, _} ->
        {:noreply,
         socket
         |> load_saved_drafts()
         |> put_flash(:error, "That draft is no longer available.")}
    end
  end

  def handle_event("resume_draft", _params, socket), do: {:noreply, socket}

  def handle_event("text_dirty", _params, %{assigns: %{mode: :text}} = socket),
    do: {:noreply, assign(socket, dirty: true)}

  def handle_event("code_init", _params, %{assigns: %{mode: :code}} = socket) do
    %{draft: draft, theirs: theirs, artifact: artifact} = socket.assigns

    html =
      draft || current_html(socket.assigns.current_scope, artifact, socket.assigns.base_version)

    {:reply, %{html: html, theirs: theirs}, assign(socket, draft: html)}
  end

  def handle_event("code_changed", %{"html" => html}, %{assigns: %{mode: :code}} = socket)
      when is_binary(html) do
    socket = assign(socket, draft: html, dirty: true)

    case save_preview(socket, html, socket.assigns.base_version, socket.assigns.theirs != nil) do
      {:ok, draft} -> {:noreply, assign(socket, frame_url: UserContent.draft_url(draft))}
      {:error, reason} -> {:noreply, put_flash(socket, :error, draft_error(reason))}
    end
  end

  def handle_event("review", _params, socket), do: {:noreply, collect(socket, :review)}

  def handle_event("text_html", %{"html" => html}, %{assigns: %{mode: :text}} = socket)
      when is_binary(html),
      do: {:noreply, collected(socket, html)}

  def handle_event("code_submit", %{"html" => html}, %{assigns: %{mode: :code}} = socket)
      when is_binary(html),
      do: {:noreply, collected(socket, html)}

  def handle_event("close_review", _params, socket), do: {:noreply, assign(socket, review: nil)}

  def handle_event("save", %{"review" => params}, %{assigns: %{review: %{html: html}}} = socket) do
    %{current_scope: scope, artifact: artifact, base_version: base, mode: mode} = socket.assigns

    attrs = %{
      html: html,
      change_summary: blank_to_nil(params["change_summary"]),
      source: if(mode == :text, do: :web_text, else: :web_code)
    }

    case Library.create_version(scope, artifact.id, base, attrs) do
      {:ok, artifact} ->
        delete_session_draft(socket)

        {:noreply,
         socket
         |> reset_editing()
         |> refresh(artifact)
         |> put_flash(:info, "Saved v#{artifact.current_version_number}.")}

      {:error, {:conflict, conflict}} ->
        {:noreply, assign(socket, review: nil, draft: html, conflict: conflict)}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, put_flash(socket, :error, changeset_error(changeset))}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "You can't edit this artifact.")}
    end
  end

  def handle_event("discard", _params, socket) do
    delete_session_draft(socket)

    {:noreply, socket |> reset_editing() |> refresh(socket.assigns.artifact)}
  end

  ## Conflicts

  def handle_event("conflict_diff", _params, %{assigns: %{conflict: %{} = conflict}} = socket) do
    {:noreply,
     show_diff(socket, conflict.base_version, conflict.current_version, "Their changes")}
  end

  def handle_event("conflict_merge", _params, %{assigns: %{conflict: %{}}} = socket),
    do: {:noreply, collect(socket, :merge)}

  ## History

  def handle_event("toggle_panel", %{"panel" => panel}, socket)
      when panel in ["history", "comments"] do
    panel = String.to_existing_atom(panel)

    socket =
      socket
      |> close_panel()
      |> then(&if(socket.assigns.panel == panel, do: &1, else: open_panel(&1, panel)))

    {:noreply, socket}
  end

  def handle_event("view_version", %{"number" => number}, socket),
    do: {:noreply, view_version(socket, parse_int(number))}

  def handle_event("view_version", _params, socket), do: {:noreply, view_version(socket, nil)}

  def handle_event("diff", %{"from" => from, "to" => to}, socket) do
    {from, to} = {parse_int(from), parse_int(to)}
    {:noreply, show_diff(socket, from, to, "Changes from v#{from} to v#{to}")}
  end

  def handle_event("close_diff", _params, socket), do: {:noreply, assign(socket, diff: nil)}

  def handle_event("restore", %{"number" => number}, socket) do
    %{current_scope: scope, artifact: artifact} = socket.assigns
    number = parse_int(number)

    case Library.restore_version(scope, artifact.id, number, artifact.current_version_number) do
      {:ok, artifact} ->
        {:noreply,
         socket
         |> refresh(artifact)
         |> put_flash(:info, "Restored v#{number} as v#{artifact.current_version_number}.")}

      {:error, {:conflict, _}} ->
        {:noreply,
         put_flash(socket, :error, "Someone saved a new version just now. Check it, then retry.")}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "That version couldn't be restored.")}
    end
  end

  ## Sharing

  def handle_event("share_dialog", _params, socket),
    do: {:noreply, assign(socket, share_open: true)}

  def handle_event("close_share", _params, socket),
    do: {:noreply, assign(socket, share_open: false)}

  def handle_event("toggle_share", _params, socket) do
    %{current_scope: scope, artifact: artifact} = socket.assigns

    if artifact.visibility == :public_link,
      do: share_result(socket, Library.unshare_artifact(scope, artifact.id)),
      else: share_result(socket, Library.share_artifact(scope, artifact.id))
  end

  def handle_event("regenerate_share", _params, socket) do
    %{current_scope: scope, artifact: artifact} = socket.assigns
    share_result(socket, Library.share_artifact(scope, artifact.id, regenerate: true))
  end

  ## Comments

  def handle_event("comment_status", %{"status" => status}, socket)
      when status in ["open", "resolved"] do
    {:noreply,
     socket |> assign(comment_status: String.to_existing_atom(status)) |> load_threads()}
  end

  # Selections come from the view frame, where the artifact's own scripts
  # could post too; an anchor is only ever a suggestion the person sees
  # before commenting.
  def handle_event("selection", %{"anchor" => %{"quote" => quote} = anchor}, socket)
      when is_binary(quote) and quote != "" do
    if socket.assigns.mode == :view and is_nil(socket.assigns.viewing) do
      {:noreply,
       assign(socket,
         anchor: %{
           quote: String.slice(quote, 0, 500),
           selector: anchor["selector"] |> to_string() |> String.slice(0, 255)
         }
       )}
    else
      {:noreply, socket}
    end
  end

  def handle_event("selection", _params, socket), do: {:noreply, socket}

  def handle_event("clear_anchor", _params, socket), do: {:noreply, assign(socket, anchor: nil)}

  def handle_event("add_comment", %{"comment" => %{"body" => body}}, socket) do
    %{current_scope: scope, artifact: artifact, anchor: anchor} = socket.assigns

    attrs = %{
      body: body,
      anchor_quote: anchor && anchor.quote,
      anchor_selector: anchor && anchor.selector
    }

    case Discussions.add_comment(scope, artifact.id, attrs) do
      {:ok, comment} ->
        {:noreply,
         socket
         |> assign(anchor: nil, comment_status: :open, active_comment: comment.id)
         |> reset_comment_forms()
         |> load_threads()}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, comment_form: to_form(changeset, as: :comment))}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "You can't comment here.")}
    end
  end

  def handle_event("reply_to", %{"id" => id}, socket),
    do: {:noreply, socket |> reset_comment_forms() |> assign(reply_to: parse_int(id))}

  def handle_event("reply_to", _params, socket),
    do: {:noreply, socket |> reset_comment_forms() |> assign(reply_to: nil)}

  def handle_event("reply", %{"reply" => %{"body" => body}}, socket) do
    case Discussions.reply_to_comment(socket.assigns.current_scope, socket.assigns.reply_to, %{
           body: body
         }) do
      {:ok, _reply} ->
        {:noreply, socket |> reset_comment_forms() |> assign(reply_to: nil) |> load_threads()}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, reply_form: to_form(changeset, as: :reply))}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "You can't reply here.")}
    end
  end

  def handle_event(event, %{"id" => id}, socket)
      when event in ["resolve_comment", "reopen_comment"] do
    scope = socket.assigns.current_scope

    result =
      if event == "resolve_comment",
        do: Discussions.resolve_comment(scope, id),
        else: Discussions.reopen_comment(scope, id)

    case result do
      {:ok, _comment} -> {:noreply, load_threads(socket)}
      {:error, _} -> {:noreply, put_flash(socket, :error, "You can't change that comment.")}
    end
  end

  def handle_event("focus_comment", %{"id" => id}, socket),
    do: {:noreply, socket |> assign(active_comment: parse_int(id)) |> push_highlights()}

  def handle_event("anchors_found", %{"found" => found}, socket) when is_list(found) do
    ids = for id <- found, n = parse_int(id), n > 0, into: MapSet.new(), do: n
    {:noreply, assign(socket, found: ids)}
  end

  @impl true
  def handle_info({:comment, %{artifact_id: id}}, %{assigns: %{artifact: %{id: id}}} = socket) do
    {:noreply, socket |> count_open() |> load_threads()}
  end

  def handle_info({:share_changed, _}, socket) do
    {:ok, artifact} =
      Library.get_artifact(socket.assigns.current_scope, socket.assigns.artifact.id)

    {:noreply, assign(socket, artifact: artifact)}
  end

  def handle_info(%Phoenix.Socket.Broadcast{event: "presence_diff"}, socket) do
    {:noreply, assign(socket, present: Presence.list_present(socket.assigns.artifact.id))}
  end

  def handle_info({:artifact_version, %{artifact_id: id, number: number}}, socket) do
    case Library.get_artifact(socket.assigns.current_scope, id) do
      {:ok, artifact} -> {:noreply, new_version(socket, artifact, number)}
      {:error, _} -> {:noreply, push_navigate(socket, to: ~p"/o/#{socket.assigns.org_slug}")}
    end
  end

  def handle_info(_message, socket), do: {:noreply, socket}

  # While editing, a newer version never replaces the person's work: it is
  # flagged as a conflict and the frame stays as it is.
  defp new_version(%{assigns: %{mode: mode, base_version: base}} = socket, artifact, number)
       when mode != :view and number > base do
    conflict = %{
      base_version: base,
      current_version: artifact.current_version_number,
      changes_since: Library.list_versions(socket.assigns.current_scope, artifact.id, after: base)
    }

    assign(socket, artifact: artifact, conflict: conflict)
  end

  defp new_version(%{assigns: %{mode: :view, viewing: selected}} = socket, artifact, _number)
       when is_integer(selected) do
    socket
    |> assign(artifact: artifact, page_title: artifact.title)
    |> load_versions()
  end

  defp new_version(%{assigns: %{mode: :view}} = socket, artifact, _number),
    do: refresh(socket, artifact)

  defp new_version(socket, artifact, _number), do: assign(socket, artifact: artifact)

  ## Helpers

  defp share_result(socket, {:ok, _artifact}) do
    {:ok, artifact} =
      Library.get_artifact(socket.assigns.current_scope, socket.assigns.artifact.id)

    {:noreply, assign(socket, artifact: artifact)}
  end

  defp share_result(socket, {:error, _}),
    do: {:noreply, put_flash(socket, :error, "You can't change sharing for this artifact.")}

  defp open_panel(socket, :history), do: socket |> assign(panel: :history) |> load_versions()

  defp open_panel(socket, :comments),
    do: socket |> assign(panel: :comments, found: nil) |> load_threads()

  defp close_panel(%{assigns: %{panel: :history}} = socket),
    do: socket |> assign(panel: nil) |> view_version(nil)

  defp close_panel(%{assigns: %{panel: :comments}} = socket) do
    socket
    |> assign(panel: nil, active_comment: nil)
    |> push_event("frame:highlight", %{anchors: [], active: nil})
  end

  defp close_panel(socket), do: socket

  defp load_threads(%{assigns: %{panel: :comments}} = socket) do
    %{current_scope: scope, artifact: artifact, comment_status: status} = socket.assigns

    socket
    |> assign(threads: Discussions.list_comments(scope, artifact.id, status: status))
    |> push_highlights()
  end

  defp load_threads(socket), do: socket

  # Open threads' anchors are highlighted in the frame; the bridge reports
  # which ones it could still find.
  defp push_highlights(socket) do
    anchors =
      for c <- socket.assigns.threads, c.status == :open, c.anchor_quote do
        %{id: c.id, selector: c.anchor_selector, quote: c.anchor_quote}
      end

    push_event(socket, "frame:highlight", %{
      anchors: anchors,
      active: socket.assigns.active_comment
    })
  end

  defp count_open(socket) do
    %{current_scope: scope, artifact: artifact} = socket.assigns

    assign(socket,
      open_count: length(Discussions.list_comments(scope, artifact.id, status: :open))
    )
  end

  # A fresh input id each time makes LiveView replace the textarea, which
  # clears what the person typed after they post.
  defp reset_comment_forms(socket) do
    n = System.unique_integer([:positive])

    assign(socket,
      comment_form: to_form(%{"body" => ""}, as: :comment, id: "comment-#{n}"),
      reply_form: to_form(%{"body" => ""}, as: :reply, id: "reply-#{n}")
    )
  end

  defp track_action(socket, action) do
    if connected?(socket) do
      %{current_scope: scope, artifact: artifact} = socket.assigns

      Presence.update(self(), Presence.topic(artifact.id), "user:#{scope.user.id}", fn meta ->
        Map.merge(meta, %{
          action: action,
          draft_session: if(action == :editing, do: socket.assigns.draft_session)
        })
      end)
    end

    socket
  end

  defp start_editing(socket, :text) do
    %{artifact: artifact} = socket.assigns
    secret = UserContent.edit_secret()

    socket
    |> close_panel()
    |> reset_editing()
    |> assign(
      mode: :text,
      base_version: artifact.current_version_number,
      draft_session: Ecto.UUID.generate(),
      edit_secret: secret,
      frame_url: UserContent.version_url(current_version_ref(artifact), {:edit, secret}),
      viewing: nil,
      panel: nil
    )
    |> track_action(:editing)
  end

  defp start_editing(socket, :code) do
    %{artifact: artifact} = socket.assigns

    socket
    |> close_panel()
    |> reset_editing()
    |> assign(
      mode: :code,
      draft_session: Ecto.UUID.generate(),
      base_version: artifact.current_version_number,
      editor_key: artifact.current_version_number,
      frame_url: UserContent.version_url(current_version_ref(artifact)),
      viewing: nil,
      panel: nil
    )
    |> track_action(:editing)
    |> load_saved_drafts()
  end

  defp load_saved_drafts(socket) do
    drafts = Library.list_drafts(socket.assigns.current_scope, socket.assigns.artifact.id)

    socket
    |> assign(has_saved_drafts: drafts != [])
    |> stream(:saved_drafts, drafts, reset: true)
  end

  defp save_preview(socket, html, base, comparing) do
    %{current_scope: scope, artifact: artifact, draft_session: session} = socket.assigns
    Library.put_draft(scope, artifact.id, html, session, base, comparing)
  end

  defp delete_session_draft(%{assigns: %{draft_session: session}} = socket)
       when is_binary(session) do
    Library.delete_draft(socket.assigns.current_scope, socket.assigns.artifact.id, session)
  end

  defp delete_session_draft(_socket), do: :ok

  # Asks the editor for the person's HTML; it arrives as "text_html" or
  # "code_submit" and `collected/2` finishes `action`.
  defp collect(%{assigns: %{mode: :text}} = socket, action),
    do: socket |> assign(collecting: action) |> push_event("frame:serialize", %{})

  defp collect(%{assigns: %{mode: :code}} = socket, action),
    do: socket |> assign(collecting: action) |> push_event("code:collect", %{})

  defp collect(socket, _action), do: socket

  defp collected(%{assigns: %{collecting: :merge}} = socket, html) do
    %{current_scope: scope, artifact: artifact, conflict: conflict} = socket.assigns

    case save_preview(socket, html, conflict.current_version, true) do
      {:ok, draft} ->
        assign(socket,
          mode: :code,
          base_version: conflict.current_version,
          editor_key: "merge-#{conflict.current_version}",
          draft: html,
          theirs: current_html(scope, artifact, conflict.current_version),
          edit_secret: nil,
          conflict: nil,
          collecting: nil,
          dirty: true,
          frame_url: UserContent.draft_url(draft)
        )

      {:error, reason} ->
        socket
        |> assign(draft: html, dirty: true, collecting: nil)
        |> put_flash(:error, draft_error(reason))
    end
  end

  defp collected(socket, html) do
    %{current_scope: scope, artifact: artifact, base_version: base} = socket.assigns
    original = current_html(scope, artifact, base)
    html = keep_doctype(original, html, socket.assigns.mode)
    hunks = Library.Diff.hunks(original, html)

    assign(socket,
      collecting: nil,
      draft: html,
      review: %{html: html, hunks: hunks},
      review_form: to_form(%{"change_summary" => ""}, as: :review)
    )
  end

  # The browser re-spells the doctype it parsed; keep the author's spelling
  # so a text edit doesn't touch the first line.
  @doctype ~r/\A\s*<!doctype[^>]*>/i
  defp keep_doctype(original, html, :text) do
    with [theirs] <- Regex.run(@doctype, original),
         [ours] <- Regex.run(@doctype, html),
         true <- normalize_space(theirs) == normalize_space(ours) do
      theirs <> String.replace_prefix(html, ours, "")
    else
      _ -> html
    end
  end

  defp keep_doctype(_original, html, _mode), do: html

  defp normalize_space(doctype),
    do: doctype |> String.downcase() |> String.split() |> Enum.join(" ")

  defp reset_editing(%{assigns: %{mode: mode}} = socket) when mode != :view do
    socket |> track_action(:viewing) |> assign(mode: :view) |> reset_editing()
  end

  defp reset_editing(socket) do
    assign(socket,
      mode: :view,
      base_version: nil,
      draft_session: nil,
      has_saved_drafts: false,
      edit_secret: nil,
      editor_key: nil,
      dirty: false,
      draft: nil,
      theirs: nil,
      conflict: nil,
      collecting: nil,
      review: nil,
      review_form: nil
    )
  end

  defp view_version(socket, nil) do
    assign(socket,
      viewing: nil,
      frame_url: UserContent.version_url(current_version_ref(socket.assigns.artifact))
    )
  end

  defp view_version(socket, number) do
    %{current_scope: scope, artifact: artifact} = socket.assigns

    case Library.get_version(scope, artifact.id, number) do
      {:ok, %{number: ^number} = version} when number != artifact.current_version_number ->
        assign(socket, viewing: number, frame_url: UserContent.version_url(version))

      _ ->
        view_version(socket, nil)
    end
  end

  defp show_diff(socket, from, to, title) do
    case Library.diff_versions(socket.assigns.current_scope, socket.assigns.artifact.id, from, to) do
      {:ok, hunks} -> assign(socket, diff: %{title: title, hunks: hunks})
      {:error, _} -> put_flash(socket, :error, "Those versions couldn't be compared.")
    end
  end

  defp load_versions(socket) do
    assign(socket,
      versions: Library.list_versions(socket.assigns.current_scope, socket.assigns.artifact.id)
    )
  end

  # Write results don't carry preloads, so reload what the page shows.
  defp refresh(socket, artifact) do
    {:ok, artifact} = Library.get_artifact(socket.assigns.current_scope, artifact.id)
    socket = assign_artifact(socket, artifact)
    socket = assign(socket, viewing: nil)
    if socket.assigns.panel == :history, do: load_versions(socket), else: socket
  end

  # A fresh token is minted only when the artifact changes; re-renders keep
  # the same URL so the frame doesn't reload.
  defp assign_artifact(socket, artifact) do
    assign(socket,
      artifact: artifact,
      page_title: artifact.title,
      frame_url: UserContent.version_url(current_version_ref(artifact))
    )
  end

  defp current_html(scope, artifact, number) do
    {:ok, version} = Library.get_version(scope, artifact.id, number)
    version.html
  end

  defp source_label(%{source: :mcp}), do: "via MCP"
  defp source_label(%{source: :web_text}), do: "text edit"
  defp source_label(%{source: :web_code}), do: "code edit"
  defp source_label(%{source: :restore, restored_from_number: n}), do: "restored v#{n}"

  defp draft_error(%Ecto.Changeset{errors: errors}) do
    case errors[:html] do
      {_, [validation: :required]} -> "Enter some HTML to preview this draft."
      _ -> "This draft exceeds the 5 MB preview limit. Shorten it and try again."
    end
  end

  defp draft_error(_reason), do: "This draft could not be saved for preview."

  defp changeset_error(changeset) do
    if Keyword.has_key?(changeset.errors, :html),
      do: "That document is too large to save (5 MB at most).",
      else: "That version couldn't be saved."
  end

  defp blank_to_nil(value) when is_binary(value) do
    case String.trim(value) do
      "" -> nil
      value -> value
    end
  end

  defp blank_to_nil(_value), do: nil

  defp parse_int(value) when is_integer(value), do: value

  defp parse_int(value) when is_binary(value) do
    case Integer.parse(value) do
      {n, ""} -> n
      _ -> 0
    end
  end
end
