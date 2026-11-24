defmodule SideboardWeb.ArtifactComponents do
  @moduledoc """
  Components for showing artifacts. Artifact HTML only ever appears inside a
  sandboxed iframe pointing at the usercontent origin; titles, descriptions
  and tags are plain text and always escaped by HEEx.
  """
  use SideboardWeb, :html

  alias Sideboard.Accounts.User
  alias Sideboard.Agents
  alias Sideboard.Agents.Agent
  alias Sideboard.Orgs
  alias SideboardWeb.UserContent

  @doc """
  The live artifact in a sandboxed frame.

  The hook remembers the reader's scroll position (reported by the bridge)
  and restores it when the frame reloads with a new version.
  """
  attr :id, :string, required: true
  attr :src, :string, required: true
  attr :title, :string, required: true
  attr :class, :any, default: nil
  attr :comments, :boolean, default: true
  attr :secret, :string, default: nil, doc: "the edit-mode frame's message secret"

  def artifact_frame(assigns) do
    assigns = assign(assigns, :sandbox, UserContent.sandbox())

    ~H"""
    <div
      id={@id}
      phx-hook=".ArtifactFrame"
      class={@class}
      data-secret={@secret}
      data-comments={to_string(@comments)}
    >
      <iframe
        src={@src}
        title={@title}
        sandbox={@sandbox}
        referrerpolicy="no-referrer"
        class="w-full h-full bg-white"
      ></iframe>
    </div>
    <script :type={Phoenix.LiveView.ColocatedHook} name=".ArtifactFrame">
      // The frame has an opaque origin, so messages are trusted by source
      // (our own iframe's window) rather than by origin. In view mode the
      // artifact's own scripts share that window and can post anything, so
      // only harmless messages are acted on. Edited HTML is accepted only
      // with the edit frame's secret: in edit mode no artifact script runs,
      // and a page the frame navigates to never learns the secret.
      export default {
        mounted() {
          this.scrollY = 0
          this.restoreY = null
          this.highlights = null
          this.onMessage = (event) => {
            const frame = this.frame()
            if (!frame || event.source !== frame.contentWindow) return
            const data = event.data
            if (!data || data.sideboard !== 1) return
            const secret = this.el.dataset.secret
            const signed = secret && data.secret === secret

            if (data.type === "ready") {
              if (this.restoreY) this.post({type: "scroll_to", y: this.restoreY})
              this.restoreY = null
              if (this.highlights && !secret) this.post(this.highlights)
            } else if (data.type === "scroll") {
              this.scrollY = Number(data.y) || 0
            } else if (data.type === "dirty" && signed) {
              this.pushEvent("text_dirty", {})
            } else if (data.type === "html" && signed && typeof data.html === "string") {
              this.pushEvent("text_html", {html: data.html})
            } else if (data.type === "selection" && !secret && this.el.dataset.comments === "true") {
              this.pushEvent("selection", {anchor: this.cleanAnchor(data.anchor)})
            } else if (data.type === "anchors" && this.el.dataset.comments === "true" && Array.isArray(data.found)) {
              this.pushEvent("anchors_found", {found: data.found.map(String)})
            }
          }
          window.addEventListener("message", this.onMessage)
          this.handleEvent("frame:serialize", () => this.post({type: "serialize"}))
          this.handleEvent("frame:highlight", ({anchors, active}) => {
            this.highlights = {type: "highlight", anchors, active}
            this.post(this.highlights)
          })
        },
        frame() {
          return this.el.querySelector("iframe")
        },
        post(message) {
          const frame = this.frame()
          if (frame && frame.contentWindow) frame.contentWindow.postMessage(message, "*")
        },
        // Only the fields we use, as the types we expect.
        cleanAnchor(anchor) {
          if (!anchor || typeof anchor.quote !== "string") return null
          const rect = this.frame().getBoundingClientRect()
          return {
            selector: String(anchor.selector || "").slice(0, 255),
            quote: anchor.quote.slice(0, 500),
            top: rect.top + (Number(anchor.bottom) || 0),
            left: rect.left + (Number(anchor.left) || 0)
          }
        },
        beforeUpdate() {
          this.restoreY = this.scrollY
        },
        destroyed() {
          window.removeEventListener("message", this.onMessage)
        }
      }
    </script>
    """
  end

  @doc """
  A scaled-down, non-interactive live preview of an artifact.
  """
  attr :artifact, :map, required: true

  def artifact_thumb(assigns) do
    assigns =
      assign(assigns,
        src: UserContent.version_url(current_version_ref(assigns.artifact)),
        sandbox: UserContent.sandbox()
      )

    ~H"""
    <div class="aspect-[16/10] bg-base-200 px-4 pt-4 overflow-hidden" aria-hidden="true">
      <div class="relative size-full overflow-hidden rounded-t-lg bg-white ring-1 ring-base-300 transition-transform duration-300 group-hover:-translate-y-0.5">
        <iframe
          src={@src}
          sandbox={@sandbox}
          referrerpolicy="no-referrer"
          loading="lazy"
          tabindex="-1"
          class="absolute top-0 left-0 w-[400%] h-[400%] origin-top-left scale-25 pointer-events-none border-0"
        ></iframe>
      </div>
    </div>
    """
  end

  attr :tags, :list, required: true
  attr :org_slug, :string, required: true

  def tag_list(assigns) do
    ~H"""
    <div :if={@tags != []} class="flex flex-wrap gap-1">
      <.link
        :for={tag <- @tags}
        patch={~p"/o/#{@org_slug}?#{[tag: tag.name]}"}
        class="rounded-full bg-base-300/60 px-2 py-0.5 text-xs font-medium text-base-content/75 hover:bg-base-300"
      >
        #{tag.name}
      </.link>
    </div>
    """
  end

  @doc """
  A line diff from `Sideboard.Library.Diff.hunks/3`, or a size summary when
  the documents are too large to diff exactly.
  """
  attr :id, :string, required: true
  attr :hunks, :any, required: true

  def line_diff(%{hunks: {:too_large, stats}} = assigns) do
    assigns = assign(assigns, :stats, stats)

    ~H"""
    <p id={@id} class="text-sm text-base-content/70">
      Too large to show line by line: +{@stats.added} −{@stats.removed} lines.
    </p>
    """
  end

  def line_diff(%{hunks: []} = assigns) do
    ~H"""
    <p id={@id} class="text-sm text-base-content/70">No changes.</p>
    """
  end

  def line_diff(assigns) do
    ~H"""
    <div id={@id} class="space-y-3 font-mono text-xs overflow-x-auto">
      <table :for={hunk <- @hunks} class="w-full border border-base-300 rounded-xl overflow-hidden">
        <tr
          :for={{op, old_no, new_no, text} <- hunk}
          class={[op == :ins && "bg-success/15", op == :del && "bg-error/15"]}
          data-op={op}
        >
          <td class="w-10 px-1 text-right text-base-content/50 select-none">{old_no}</td>
          <td class="w-10 px-1 text-right text-base-content/50 select-none">{new_no}</td>
          <td class="w-4 select-none">{diff_marker(op)}</td>
          <td class="whitespace-pre-wrap break-all pr-2">{text}</td>
        </tr>
      </table>
    </div>
    """
  end

  defp diff_marker(:ins), do: "+"
  defp diff_marker(:del), do: "−"
  defp diff_marker(:eq), do: ""

  @doc """
  Who wrote something: an agent's label such as "Claude (Sean's)", or the
  person's name.
  """
  def author_label(_user, %Agent{} = agent), do: Agents.label(agent)
  def author_label(%User{} = user, _agent), do: Orgs.display_name(user)
  def author_label(_user, _agent), do: "Someone"

  @doc """
  What the usercontent token needs to serve an artifact's current version.
  """
  def current_version_ref(artifact) do
    %{org_id: artifact.org_id, artifact_id: artifact.id, id: artifact.current_version_id}
  end

  @doc """
  A short relative time such as "5m ago".
  """
  def time_ago(%DateTime{} = at, now \\ DateTime.utc_now()) do
    seconds = max(DateTime.diff(now, at), 0)

    cond do
      seconds < 60 -> "just now"
      seconds < 3600 -> "#{div(seconds, 60)}m ago"
      seconds < 86_400 -> "#{div(seconds, 3600)}h ago"
      seconds < 30 * 86_400 -> "#{div(seconds, 86_400)}d ago"
      true -> Calendar.strftime(at, "%b %-d, %Y")
    end
  end
end
