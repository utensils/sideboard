defmodule SideboardWeb.ShareLive.Show do
  @moduledoc """
  An artifact behind a public link: read-only, no sign-in, no comments or
  history. The link's token is the only credential; turning sharing off or
  regenerating the link ends access, including for pages already open.
  """
  use SideboardWeb, :live_view

  import SideboardWeb.ArtifactComponents

  alias Sideboard.Library
  alias SideboardWeb.UserContent

  @impl true
  def render(assigns) do
    ~H"""
    <main class="min-h-screen flex flex-col">
      <header class="navbar bg-base-100 border-b border-base-300 px-4 sm:px-6 gap-3">
        <div class="flex-1 min-w-0">
          <h1 id="shared-title" class="font-semibold truncate">{@artifact && @artifact.title}</h1>
          <p :if={@artifact && @artifact.description} class="text-sm text-base-content/70 truncate">
            {@artifact.description}
          </p>
        </div>
        <span class="text-xs text-base-content/60">Shared with Sideboard</span>
      </header>

      <div :if={@artifact} class="flex-1 p-2 sm:p-4">
        <.artifact_frame
          id="artifact-frame"
          src={@frame_url}
          title={@artifact.title}
          class="h-[calc(100vh-6rem)] rounded-box border border-base-300 overflow-hidden"
        />
      </div>

      <div :if={!@artifact} id="share-gone" class="flex-1 grid place-items-center p-8 text-center">
        <p class="text-base-content/70">This link isn't shared anymore.</p>
      </div>
    </main>
    """
  end

  @impl true
  def mount(%{"token" => token}, _session, socket) do
    case Library.get_shared_artifact(token) do
      {:ok, artifact} ->
        if connected?(socket),
          do: Phoenix.PubSub.subscribe(Sideboard.PubSub, Library.artifact_topic(artifact.id))

        {:ok,
         socket
         |> assign(token: token)
         |> assign_artifact(artifact), layout: false}

      {:error, :not_found} ->
        raise SideboardWeb.ShareLive.NotFound
    end
  end

  # Re-checks the link on every change, so turning sharing off reaches open
  # pages with the next version.
  @impl true
  def handle_info({:artifact_version, _}, socket) do
    case Library.get_shared_artifact(socket.assigns.token) do
      {:ok, artifact} -> {:noreply, assign_artifact(socket, artifact)}
      {:error, _} -> {:noreply, assign(socket, artifact: nil, frame_url: nil)}
    end
  end

  def handle_info({:share_changed, _}, socket), do: handle_info({:artifact_version, nil}, socket)
  def handle_info(_message, socket), do: {:noreply, socket}

  defp assign_artifact(socket, artifact) do
    assign(socket,
      artifact: artifact,
      page_title: artifact.title,
      frame_url: UserContent.version_url(current_version_ref(artifact))
    )
  end
end

defmodule SideboardWeb.ShareLive.NotFound do
  @moduledoc false
  defexception message: "shared artifact not found", plug_status: 404
end
