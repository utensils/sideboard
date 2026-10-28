defmodule SideboardWeb.CommentComponents do
  @moduledoc """
  The comments panel and presence avatars on the artifact page. Comment
  bodies and anchor quotes are plain text from people and agents and are
  always escaped by HEEx.
  """
  use SideboardWeb, :html

  import SideboardWeb.ArtifactComponents, only: [author_label: 2, time_ago: 1]

  @doc """
  The people and agents on an artifact right now.
  """
  attr :present, :list, required: true

  def presence_list(assigns) do
    ~H"""
    <div id="presence" class="flex items-center -space-x-2" aria-label="Here now">
      <div
        :for={p <- @present}
        id={"present-#{String.replace(p.key, ":", "-")}"}
        class="tooltip tooltip-bottom"
        data-tip={"#{p.name} · #{p.action}"}
      >
        <div class={[
          "avatar avatar-placeholder",
          p.action == :editing && "avatar-online"
        ]}>
          <div class={[
            "w-8 rounded-full ring-2 ring-base-100 text-xs",
            if(p.kind == :agent,
              do: "bg-secondary text-secondary-content",
              else: "bg-neutral text-neutral-content"
            )
          ]}>
            <.icon :if={p.kind == :agent} name="hero-sparkles-micro" class="size-4" />
            <span :if={p.kind != :agent}>{initials(p.name)}</span>
          </div>
        </div>
      </div>
    </div>
    """
  end

  defp initials(name) do
    name
    |> String.split(~r/[\s@.]+/, trim: true)
    |> Enum.take(2)
    |> Enum.map_join(&String.first/1)
    |> String.upcase()
  end

  @doc """
  Threads plus the form for a new one.
  """
  attr :threads, :list, required: true
  attr :status, :atom, required: true
  attr :anchor, :map, default: nil
  attr :found, :any, required: true, doc: "ids whose anchors the frame located, or nil"
  attr :active, :integer, default: nil
  attr :can_comment, :boolean, required: true
  attr :form, :any, required: true
  attr :reply_to, :integer, default: nil
  attr :reply_form, :any, required: true

  def comments_panel(assigns) do
    ~H"""
    <aside
      id="comments-panel"
      class="lg:w-96 shrink-0 rounded-box border border-base-300 bg-base-100 p-3 max-h-[calc(100vh-14rem)] overflow-y-auto space-y-3"
    >
      <div class="flex items-center justify-between">
        <h2 class="font-semibold">Comments</h2>
        <div class="join">
          <button
            :for={status <- [:open, :resolved]}
            id={"comments-#{status}"}
            class={["btn btn-xs join-item", @status == status && "btn-active"]}
            phx-click="comment_status"
            phx-value-status={status}
          >
            {if status == :open, do: "Open", else: "Resolved"}
          </button>
        </div>
      </div>

      <.form
        :if={@can_comment}
        for={@form}
        id="comment-form"
        phx-submit="add_comment"
        class="space-y-2"
      >
        <div
          :if={@anchor}
          id="comment-anchor"
          class="text-xs border-l-4 border-warning pl-2 flex gap-2 items-start"
        >
          <q class="flex-1 italic line-clamp-3">{@anchor.quote}</q>
          <button
            type="button"
            class="btn btn-xs btn-ghost btn-square"
            phx-click="clear_anchor"
            aria-label="Don't anchor"
          >
            <.icon name="hero-x-mark-micro" class="size-4" />
          </button>
        </div>
        <p :if={!@anchor} class="text-xs text-base-content/60">
          Select text in the artifact to comment on it.
        </p>
        <.input
          field={@form[:body]}
          type="textarea"
          placeholder="Add a comment"
          rows="2"
          class="textarea textarea-sm w-full"
        />
        <button class="btn btn-sm btn-primary">Comment</button>
      </.form>

      <p :if={@threads == []} id="comments-empty" class="text-sm text-base-content/60">
        {if @status == :open, do: "No open comments.", else: "No resolved comments."}
      </p>

      <article
        :for={c <- @threads}
        id={"comment-#{c.id}"}
        class={[
          "rounded-box border p-2 text-sm space-y-2",
          if(@active == c.id, do: "border-warning", else: "border-base-300")
        ]}
      >
        <.comment_head comment={c} />
        <button
          :if={c.anchor_quote}
          class="block text-left text-xs border-l-4 border-warning/60 pl-2 italic w-full"
          phx-click="focus_comment"
          phx-value-id={c.id}
        >
          <q class="line-clamp-2">{c.anchor_quote}</q>
          <span
            :if={@found && c.status == :open && !MapSet.member?(@found, c.id)}
            class="badge badge-xs badge-ghost not-italic"
            id={"detached-#{c.id}"}
          >
            text changed since
          </span>
        </button>
        <p class="whitespace-pre-wrap break-words">{c.body}</p>

        <div :for={r <- c.replies} id={"comment-#{r.id}"} class="ml-3 pl-2 border-l border-base-300">
          <.comment_head comment={r} />
          <p class="whitespace-pre-wrap break-words">{r.body}</p>
        </div>

        <p :if={c.status == :resolved} class="text-xs text-base-content/60">
          Resolved by {author_label(c.resolved_by_user, c.resolved_by_agent)}
        </p>

        <div :if={@can_comment} class="flex gap-1">
          <button
            :if={@reply_to != c.id}
            class="btn btn-xs btn-ghost"
            phx-click="reply_to"
            phx-value-id={c.id}
          >
            Reply
          </button>
          <button
            id={"toggle-resolved-#{c.id}"}
            class="btn btn-xs btn-ghost"
            phx-click={if c.status == :open, do: "resolve_comment", else: "reopen_comment"}
            phx-value-id={c.id}
          >
            {if c.status == :open, do: "Resolve", else: "Reopen"}
          </button>
        </div>

        <.form
          :if={@reply_to == c.id}
          for={@reply_form}
          id={"reply-form-#{c.id}"}
          phx-submit="reply"
          class="space-y-1"
        >
          <.input
            field={@reply_form[:body]}
            type="textarea"
            rows="2"
            placeholder="Reply"
            class="textarea textarea-sm w-full"
          />
          <div class="flex gap-1">
            <button class="btn btn-xs btn-primary">Reply</button>
            <button type="button" class="btn btn-xs btn-ghost" phx-click="reply_to">Cancel</button>
          </div>
        </.form>
      </article>
    </aside>
    """
  end

  attr :comment, :map, required: true

  defp comment_head(assigns) do
    ~H"""
    <div class="flex items-center gap-1 text-xs text-base-content/70">
      <.icon :if={@comment.author_agent} name="hero-sparkles-micro" class="size-3 text-secondary" />
      <span class="font-medium text-base-content">
        {author_label(@comment.author_user, @comment.author_agent)}
      </span>
      <span>· {time_ago(@comment.inserted_at)}</span>
    </div>
    """
  end
end
