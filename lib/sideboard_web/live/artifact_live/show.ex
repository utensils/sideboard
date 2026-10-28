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
    <Layouts.app flash={@flash} current_scope={@current_scope} user_orgs={@user_orgs} wide>
      <div class="breadcrumbs text-sm py-0">
        <ul>
          <li><.link navigate={~p"/o/#{@org_slug}"}>All artifacts</.link></li>
          <li :if={@artifact.folder}>
            <.link navigate={~p"/o/#{@org_slug}?#{[folder: @artifact.folder.id]}"}>
              {@artifact.folder.name}
            </.link>
          </li>
        </ul>
      </div>

      <.header>
        <span id="artifact-title">{@artifact.title}</span>
        <:subtitle>
          <span :if={@artifact.description} id="artifact-description" class="block">
            {@artifact.description}
          </span>
          <span class="text-xs" id="artifact-version">
            v{@artifact.current_version_number} · updated {time_ago(@artifact.updated_at)}
          </span>
        </:subtitle>
        <:actions>
          <div class="flex flex-wrap items-center gap-2">
            <.presence_list present={@present} />
            <%= if @mode == :view do %>
              <button
                :if={@anchor && @panel != :comments && @can_comment}
                id="comment-selection"
                class="btn btn-sm btn-warning"
                phx-click="toggle_panel"
                phx-value-panel="comments"
              >
                <.icon name="hero-chat-bubble-bottom-center-text-micro" class="size-4" />
                Comment on selection
              </button>
              <div :if={@can_write} class="join">
                <button
                  id="edit-text"
                  class="btn btn-sm join-item"
                  phx-click="edit"
                  phx-value-mode="text"
                >
                  <.icon name="hero-pencil-micro" class="size-4" /> Edit text
                </button>
                <button
                  id="edit-code"
                  class="btn btn-sm join-item"
                  phx-click="edit"
                  phx-value-mode="code"
                >
                  <.icon name="hero-code-bracket-micro" class="size-4" /> Edit code
                </button>
              </div>
              <button
                id="toggle-comments"
                class={["btn btn-sm", @panel == :comments && "btn-active"]}
                phx-click="toggle_panel"
                phx-value-panel="comments"
              >
                <.icon name="hero-chat-bubble-left-right-micro" class="size-4" /> Comments
                <span :if={@open_count > 0} id="open-count" class="badge badge-sm badge-warning">
                  {@open_count}
                </span>
              </button>
              <button
                id="toggle-history"
                class={["btn btn-sm", @panel == :history && "btn-active"]}
                phx-click="toggle_panel"
                phx-value-panel="history"
              >
                <.icon name="hero-clock-micro" class="size-4" /> History
              </button>
              <button
                :if={@can_write}
                id="open-share"
                class={["btn btn-sm", @artifact.visibility == :public_link && "btn-info"]}
                phx-click="share_dialog"
              >
                <.icon name="hero-link-micro" class="size-4" />
                {if @artifact.visibility == :public_link, do: "Shared", else: "Share"}
              </button>
              <a
                href={@frame_url}
                target="_blank"
                rel="noopener noreferrer"
                class="btn btn-sm btn-ghost"
                id="open-artifact"
              >
                <.icon name="hero-arrow-top-right-on-square-micro" class="size-4" /> Open
              </a>
            <% else %>
              <span class="badge badge-soft badge-primary" id="editing-badge">
                {if @mode == :text, do: "Editing text", else: "Editing code"} · from v{@base_version}
              </span>
              <button
                id="discard-edit"
                class="btn btn-sm btn-ghost"
                phx-click="discard"
                data-confirm={@dirty && "Discard your changes?"}
              >
                Cancel
              </button>
              <button
                id="save-edit"
                class="btn btn-sm btn-primary"
                phx-click="review"
                disabled={!@dirty}
              >
                Save…
              </button>
            <% end %>
          </div>
        </:actions>
      </.header>

      <.tag_list tags={@artifact.tags} org_slug={@org_slug} />

      <div
        :if={@conflict}
        id="conflict-alert"
        role="alert"
        class="alert alert-warning alert-soft items-start"
      >
        <.icon name="hero-exclamation-triangle" class="size-5" />
        <div class="flex-1">
          <p class="font-medium">
            This artifact changed while you were editing (v{@conflict.base_version} → v{@conflict.current_version}).
          </p>
          <ul class="text-sm mt-1">
            <li :for={v <- @conflict.changes_since}>
              v{v.number} by {author_label(v.author_user, v.author_agent)}<span :if={v.change_summary}>: {v.change_summary}</span>
            </li>
          </ul>
          <p class="text-sm mt-1">Your changes are kept until you choose what to do.</p>
        </div>
        <div class="flex flex-wrap gap-2">
          <button id="conflict-diff" class="btn btn-sm" phx-click="conflict_diff">
            View their changes
          </button>
          <button id="conflict-merge" class="btn btn-sm btn-primary" phx-click="conflict_merge">
            Merge manually
          </button>
          <button
            id="conflict-discard"
            class="btn btn-sm btn-ghost"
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
        class="alert alert-info alert-soft py-2"
      >
        <span>
          Viewing v{@viewing} — the current version is v{@artifact.current_version_number}.
        </span>
        <button id="back-to-current" class="btn btn-xs" phx-click="view_version">
          Back to current
        </button>
      </div>

      <div class="flex flex-col lg:flex-row gap-4">
        <div class="flex-1 min-w-0">
          <div :if={@mode == :code} class="grid grid-cols-1 xl:grid-cols-2 gap-4">
            <div
              id={"code-editor-#{@editor_key}"}
              phx-hook="CodeEditor"
              phx-update="ignore"
              class="h-[calc(100vh-16rem)] min-h-[28rem] overflow-auto rounded-box border border-base-300 bg-base-100 text-sm"
            >
              <div class="p-4 text-base-content/60">Loading editor…</div>
            </div>
            <.artifact_frame
              id="artifact-frame"
              src={@frame_url}
              title={"Preview of #{@artifact.title}"}
              class="h-[calc(100vh-16rem)] min-h-[28rem] rounded-box border border-base-300 overflow-hidden"
            />
          </div>
          <.artifact_frame
            :if={@mode != :code}
            id="artifact-frame"
            src={@frame_url}
            title={@artifact.title}
            secret={@edit_secret}
            class={[
              "h-[calc(100vh-14rem)] min-h-[28rem] rounded-box border overflow-hidden",
              if(@mode == :text, do: "border-primary border-2", else: "border-base-300")
            ]}
          />
        </div>

        <.comments_panel
          :if={@panel == :comments and @mode == :view}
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

        <aside
          :if={@panel == :history and @mode == :view}
          id="history-panel"
          class="lg:w-80 shrink-0 rounded-box border border-base-300 bg-base-100 p-3 max-h-[calc(100vh-14rem)] overflow-y-auto"
        >
          <h2 class="font-semibold mb-2">History</h2>
          <ul class="space-y-1">
            <li
              :for={v <- @versions}
              id={"version-#{v.number}"}
              class={[
                "rounded-box p-2 text-sm",
                (@viewing || @artifact.current_version_number) == v.number && "bg-base-200"
              ]}
            >
              <button
                class="text-left w-full"
                phx-click="view_version"
                phx-value-number={v.number}
              >
                <span class="font-medium">v{v.number}</span>
                <span :if={v.number == @artifact.current_version_number} class="badge badge-xs">
                  current
                </span>
                <span class="text-base-content/60">· {time_ago(v.inserted_at)}</span>
                <span class="block text-xs text-base-content/70">
                  {author_label(v.author_user, v.author_agent)} · {source_label(v)}
                </span>
                <span :if={v.change_summary} class="block text-xs">{v.change_summary}</span>
              </button>
              <div class="flex gap-1 mt-1">
                <button
                  :if={v.number > 1}
                  class="btn btn-xs btn-ghost"
                  phx-click="diff"
                  phx-value-from={v.number - 1}
                  phx-value-to={v.number}
                >
                  Changes
                </button>
                <button
                  :if={v.number != @artifact.current_version_number}
                  class="btn btn-xs btn-ghost"
                  phx-click="diff"
                  phx-value-from={v.number}
                  phx-value-to={@artifact.current_version_number}
                >
                  Compare to current
                </button>
                <button
                  :if={@can_write and v.number != @artifact.current_version_number}
                  id={"restore-#{v.number}"}
                  class="btn btn-xs btn-ghost"
                  phx-click="restore"
                  phx-value-number={v.number}
                  data-confirm={"Make v#{v.number} the current version? This adds a new version; nothing is lost."}
                >
                  Restore
                </button>
              </div>
            </li>
          </ul>
        </aside>
      </div>

      <dialog :if={@share_open} id="share-dialog" class="modal modal-open">
        <div class="modal-box">
          <h3 class="font-semibold">Share a read-only link</h3>
          <p class="text-sm text-base-content/70 mt-1">
            Anyone with the link can view the current version without signing in. They can't see comments or history.
          </p>
          <label class="label mt-4 cursor-pointer gap-3">
            <input
              id="share-toggle"
              type="checkbox"
              class="toggle toggle-primary"
              checked={@artifact.visibility == :public_link}
              phx-click="toggle_share"
            />
            <span>Anyone with the link can view</span>
          </label>
          <div :if={@artifact.visibility == :public_link} class="mt-3 space-y-2">
            <div class="join w-full">
              <input
                id="share-url"
                type="text"
                readonly
                value={url(~p"/s/#{@artifact.share_token}")}
                class="input input-sm join-item w-full"
              />
              <button
                class="btn btn-sm join-item"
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
              Make a new link
            </button>
          </div>
          <div class="modal-action">
            <button class="btn btn-sm" phx-click="share_dialog">Done</button>
          </div>
        </div>
        <div class="modal-backdrop" phx-click="share_dialog"></div>
      </dialog>

      <dialog :if={@diff} id="diff-dialog" class="modal modal-open">
        <div class="modal-box max-w-5xl">
          <h3 class="font-semibold mb-3">{@diff.title}</h3>
          <.line_diff id="diff-lines" hunks={@diff.hunks} />
          <div class="modal-action">
            <button class="btn btn-sm" phx-click="close_diff">Close</button>
          </div>
        </div>
        <div class="modal-backdrop" phx-click="close_diff"></div>
      </dialog>

      <dialog :if={@review} id="review-dialog" class="modal modal-open">
        <div class="modal-box max-w-5xl">
          <h3 class="font-semibold">Save as v{@base_version + 1}</h3>
          <p :if={@mode == :text} class="text-sm text-base-content/70 mt-1">
            Text edits save the document as your browser sees it, so the first save can include small formatting changes as well as yours.
          </p>
          <div class="my-3 max-h-[50vh] overflow-y-auto">
            <.line_diff id="review-diff" hunks={@review.hunks} />
          </div>
          <.form for={@review_form} id="review-form" phx-submit="save">
            <.input
              field={@review_form[:change_summary]}
              label="What changed?"
              placeholder="Optional"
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

    case Library.put_draft(socket.assigns.current_scope, socket.assigns.artifact.id, html) do
      {:ok, draft} -> {:noreply, assign(socket, frame_url: UserContent.draft_url(draft))}
      {:error, _} -> {:noreply, put_flash(socket, :error, "That draft is too large to preview.")}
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
        Library.delete_draft(scope, artifact.id)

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
    scope = socket.assigns.current_scope
    if socket.assigns.mode == :code, do: Library.delete_draft(scope, socket.assigns.artifact.id)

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
    do: {:noreply, assign(socket, share_open: !socket.assigns.share_open)}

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
        %{meta | action: action}
      end)
    end

    socket
  end

  defp start_editing(socket, :text) do
    %{artifact: artifact} = socket.assigns
    secret = UserContent.edit_secret()

    socket
    |> close_panel()
    |> track_action(:editing)
    |> reset_editing()
    |> assign(
      mode: :text,
      base_version: artifact.current_version_number,
      edit_secret: secret,
      frame_url: UserContent.version_url(current_version_ref(artifact), {:edit, secret}),
      viewing: nil,
      panel: nil
    )
  end

  defp start_editing(socket, :code) do
    %{artifact: artifact} = socket.assigns

    socket
    |> close_panel()
    |> track_action(:editing)
    |> reset_editing()
    |> assign(
      mode: :code,
      base_version: artifact.current_version_number,
      editor_key: artifact.current_version_number,
      frame_url: UserContent.version_url(current_version_ref(artifact)),
      viewing: nil,
      panel: nil
    )
  end

  # Asks the editor for the person's HTML; it arrives as "text_html" or
  # "code_submit" and `collected/2` finishes `action`.
  defp collect(%{assigns: %{mode: :text}} = socket, action),
    do: socket |> assign(collecting: action) |> push_event("frame:serialize", %{})

  defp collect(%{assigns: %{mode: :code}} = socket, action),
    do: socket |> assign(collecting: action) |> push_event("code:collect", %{})

  defp collect(socket, _action), do: socket

  defp collected(%{assigns: %{collecting: :merge}} = socket, html) do
    %{current_scope: scope, artifact: artifact, conflict: conflict} = socket.assigns
    theirs = current_html(scope, artifact, conflict.current_version)

    {:ok, draft} = Library.put_draft(scope, artifact.id, html)

    socket
    |> assign(
      mode: :code,
      base_version: conflict.current_version,
      editor_key: "merge-#{conflict.current_version}",
      draft: html,
      theirs: theirs,
      edit_secret: nil,
      conflict: nil,
      collecting: nil,
      dirty: true,
      frame_url: UserContent.draft_url(draft)
    )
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
