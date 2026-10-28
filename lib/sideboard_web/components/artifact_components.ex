defmodule SideboardWeb.ArtifactComponents do
  @moduledoc """
  Components for showing artifacts. Artifact HTML only ever appears inside a
  sandboxed iframe pointing at the usercontent origin; titles, descriptions
  and tags are plain text and always escaped by HEEx.
  """
  use SideboardWeb, :html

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

  def artifact_frame(assigns) do
    assigns = assign(assigns, :sandbox, UserContent.sandbox())

    ~H"""
    <div id={@id} phx-hook=".ArtifactFrame" class={@class}>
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
      // (our own iframe's window) rather than by origin, and only carry
      // harmless data in either direction.
      export default {
        mounted() {
          this.scrollY = 0
          this.restoreY = null
          this.onMessage = (event) => {
            const frame = this.el.querySelector("iframe")
            if (!frame || event.source !== frame.contentWindow) return
            const data = event.data
            if (!data || data.sideboard !== 1) return

            if (data.type === "ready" && this.restoreY) {
              frame.contentWindow.postMessage({type: "scroll_to", y: this.restoreY}, "*")
              this.restoreY = null
            } else if (data.type === "scroll") {
              this.scrollY = Number(data.y) || 0
            }
          }
          window.addEventListener("message", this.onMessage)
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
    <div class="relative aspect-[16/10] overflow-hidden bg-white" aria-hidden="true">
      <iframe
        src={@src}
        sandbox={@sandbox}
        referrerpolicy="no-referrer"
        loading="lazy"
        tabindex="-1"
        class="absolute top-0 left-0 w-[400%] h-[400%] origin-top-left scale-25 pointer-events-none border-0"
      ></iframe>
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
        class="badge badge-ghost badge-sm"
      >
        {tag.name}
      </.link>
    </div>
    """
  end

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
