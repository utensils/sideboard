defmodule SideboardWeb.CommentComponents do
  @moduledoc """
  The comments panel and presence avatars on the artifact page. Comment
  bodies and anchor quotes are plain text from people and agents and are
  always escaped by HEEx.
  """
  use SideboardWeb, :html

  import SideboardWeb.ArtifactComponents, only: [author_label: 2, time_ago: 1]

  @doc """
  The people and agents on an artifact right now. Whoever is editing gets a
  ring in their color.
  """
  attr :present, :list, required: true

  def presence_list(assigns) do
    ~H"""
    <div id="presence" class="flex items-center -space-x-1.5" aria-label="Here now">
      <div
        :for={p <- @present}
        id={"present-#{String.replace(p.key, ":", "-")}"}
        class="tooltip tooltip-bottom"
        data-tip={"#{p.name} · #{p.action}"}
      >
        <.avatar
          name={p.name}
          kind={if p.kind == :agent, do: :agent, else: :user}
          class={[
            "ring-2 ring-base-100",
            p.action == :editing && "outline-2 outline-offset-2",
            p.action == :editing &&
              if(p.kind == :agent, do: "outline-secondary", else: "outline-primary")
          ]}
        />
      </div>
    </div>
    """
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
    <div id="comments-panel" class="flex flex-col gap-3 min-h-0 flex-1">
      <div class="flex items-center gap-4 text-[13px]">
        <button
          :for={status <- [:open, :resolved]}
          id={"comments-#{status}"}
          class={[
            "cursor-pointer",
            if(@status == status,
              do: "font-semibold text-base-content",
              else: "font-medium text-base-content/60 hover:text-base-content"
            )
          ]}
          phx-click="comment_status"
          phx-value-status={status}
        >
          {if status == :open, do: "Open", else: "Resolved"}
        </button>
      </div>

      <div class="flex-1 min-h-0 overflow-y-auto space-y-3 -mx-1 px-1 pb-1">
        <div
          :if={@threads == []}
          id="comments-empty"
          class="text-center text-sm text-base-content/60 py-10 space-y-2"
        >
          <.icon name="hero-chat-bubble-left-right" class="size-8 opacity-40" />
          <p>{if @status == :open, do: "No open comments.", else: "No resolved comments."}</p>
        </div>

        <article
          :for={c <- @threads}
          id={"comment-#{c.id}"}
          class={[
            "rounded-2xl border bg-base-100 p-3.5 text-sm space-y-3 transition-shadow",
            if(@active == c.id,
              do: "border-accent ring-2 ring-accent",
              else: "border-base-300"
            )
          ]}
        >
          <button
            :if={c.anchor_quote}
            class="block w-full text-left text-[13px] leading-snug rounded-lg px-2.5 py-1.5 bg-highlight-soft text-highlight-ink cursor-pointer"
            phx-click="focus_comment"
            phx-value-id={c.id}
          >
            <q class="line-clamp-2">{c.anchor_quote}</q>
            <span
              :if={@found && c.status == :open && !MapSet.member?(@found, c.id)}
              class="mt-1 inline-block text-xs text-base-content/60"
              id={"detached-#{c.id}"}
            >
              text changed since
            </span>
          </button>

          <.comment_message comment={c} />

          <div :if={c.replies != []} class="space-y-3 pl-3 border-l-2 border-base-300">
            <div :for={r <- c.replies} id={"comment-#{r.id}"}>
              <.comment_message comment={r} size="sm" />
            </div>
          </div>

          <p :if={c.status == :resolved} class="text-xs text-base-content/60 flex items-center gap-1">
            <.icon name="hero-check-circle-micro" class="size-4 text-success" />
            Resolved by {author_label(c.resolved_by_user, c.resolved_by_agent)}
          </p>

          <div :if={@can_comment && @reply_to != c.id} class="flex gap-1">
            <button class="btn btn-xs btn-outline" phx-click="reply_to" phx-value-id={c.id}>
              Reply
            </button>
            <button
              id={"toggle-resolved-#{c.id}"}
              class="btn btn-xs btn-ghost"
              phx-click={if c.status == :open, do: "resolve_comment", else: "reopen_comment"}
              phx-value-id={c.id}
            >
              <.icon
                name={
                  if c.status == :open, do: "hero-check-micro", else: "hero-arrow-uturn-left-micro"
                }
                class="size-3.5"
              />
              {if c.status == :open, do: "Resolve", else: "Reopen"}
            </button>
          </div>

          <.form
            :if={@reply_to == c.id}
            for={@reply_form}
            id={"reply-form-#{c.id}"}
            phx-submit="reply"
            class="space-y-2"
          >
            <.input
              field={@reply_form[:body]}
              type="textarea"
              rows="2"
              placeholder="Reply"
              class="textarea textarea-sm w-full"
            />
            <div class="flex gap-1 justify-end">
              <button type="button" class="btn btn-xs btn-ghost" phx-click="reply_to">Cancel</button>
              <button class="btn btn-xs btn-primary">Reply</button>
            </div>
          </.form>
        </article>
      </div>

      <.form
        :if={@can_comment}
        for={@form}
        id="comment-form"
        phx-submit="add_comment"
        class="rounded-2xl border border-base-300 bg-base-100 p-2.5 space-y-2 focus-within:border-primary focus-within:ring-2 focus-within:ring-primary/20"
      >
        <div
          :if={@anchor}
          id="comment-anchor"
          class="text-[13px] leading-snug rounded-lg px-2.5 py-1.5 bg-highlight-soft text-highlight-ink flex gap-2 items-start"
        >
          <q class="flex-1 line-clamp-3">{@anchor.quote}</q>
          <button
            type="button"
            class="btn btn-xs btn-ghost btn-square -my-0.5"
            phx-click="clear_anchor"
            aria-label="Don't anchor"
          >
            <.icon name="hero-x-mark-micro" class="size-4" />
          </button>
        </div>
        <p :if={!@anchor} class="text-xs text-base-content/60 px-1">
          Select text in the artifact to comment on it.
        </p>
        <.input
          field={@form[:body]}
          type="textarea"
          placeholder="Add a comment…"
          rows="2"
          class="textarea textarea-ghost w-full px-1 focus:outline-none resize-none"
        />
        <div class="flex items-center justify-between gap-2">
          <span class="text-xs text-base-content/60 px-1">People and agents with access can reply</span>
          <button class="btn btn-sm btn-primary">Comment</button>
        </div>
      </.form>
    </div>
    """
  end

  attr :comment, :map, required: true
  attr :size, :string, default: "md"

  defp comment_message(assigns) do
    ~H"""
    <div class="flex gap-2.5">
      <.avatar
        name={author_label(@comment.author_user, @comment.author_agent)}
        kind={if @comment.author_agent, do: :agent, else: :user}
        src={@comment.author_user && @comment.author_user.avatar_url}
        size={if @size == "sm", do: "sm", else: "md"}
      />
      <div class="min-w-0 flex-1">
        <div class="flex flex-wrap items-center gap-x-1.5 text-xs text-base-content/60">
          <span class="text-sm font-semibold text-base-content">
            {author_label(@comment.author_user, @comment.author_agent)}
          </span>
          <span
            :if={@comment.author_agent}
            class="rounded-full bg-agent-soft text-agent-ink px-1.5 py-px text-[10px] font-semibold"
          >
            Agent
          </span>
          <span>· {time_ago(@comment.inserted_at)}</span>
        </div>
        <p class="whitespace-pre-wrap break-words leading-relaxed">{@comment.body}</p>
      </div>
    </div>
    """
  end
end
