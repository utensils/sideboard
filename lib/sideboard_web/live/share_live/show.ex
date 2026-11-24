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
    <main class="min-h-screen flex flex-col bg-base-200">
      <header class="flex items-center gap-4 px-4 sm:px-6 py-3 bg-base-100 border-b border-base-300">
        <div class="flex-1 min-w-0">
          <h1 id="shared-title" class="font-display text-lg font-bold truncate">
            {@artifact && @artifact.title}
          </h1>
          <p :if={@artifact && @artifact.description} class="text-sm text-base-content/65 truncate">
            {@artifact.description}
          </p>
        </div>
        <.link
          navigate={~p"/"}
          class="flex items-center gap-2 rounded-full border border-base-300 pl-1.5 pr-3 py-1 text-xs font-semibold text-base-content/70 hover:text-base-content"
        >
          <.logo class="size-5" /> Shared with Sideboard
        </.link>
      </header>

      <div :if={@artifact} class="flex-1 p-3 sm:p-6">
        <.artifact_frame
          id="artifact-frame"
          comments={false}
          src={@frame_url}
          title={@artifact.title}
          class="mx-auto max-w-6xl h-[calc(100dvh-7.5rem)] rounded-box border border-base-300 overflow-hidden shadow-[0_18px_40px_-24px_rgb(25_26_44/0.3)]"
        />
      </div>

      <div :if={!@artifact} id="share-gone" class="flex-1 grid place-items-center p-8 text-center">
        <div class="space-y-3">
          <.icon name="hero-link-slash" class="size-10 text-base-content/40" />
          <p class="font-display text-xl font-semibold">This link isn't shared anymore.</p>
          <p class="text-sm text-base-content/65">Ask whoever sent it for a new one.</p>
        </div>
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

  # Open tabs may still have the previous frame hook during a deployment.
  @impl true
  def handle_event(event, _params, socket) when event in ["selection", "anchors_found"],
    do: {:noreply, socket}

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
