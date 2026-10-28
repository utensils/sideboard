defmodule SideboardWeb.ArtifactLive.Show do
  use SideboardWeb, :live_view

  import SideboardWeb.ArtifactComponents

  alias Sideboard.Library
  alias SideboardWeb.UserContent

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
          <a
            href={@frame_url}
            target="_blank"
            rel="noopener noreferrer"
            class="btn btn-sm btn-ghost"
            id="open-artifact"
          >
            <.icon name="hero-arrow-top-right-on-square-micro" class="size-4" /> Open
          </a>
        </:actions>
      </.header>

      <.tag_list tags={@artifact.tags} org_slug={@org_slug} />

      <.artifact_frame
        id="artifact-frame"
        src={@frame_url}
        title={@artifact.title}
        class="h-[calc(100vh-14rem)] min-h-[28rem] rounded-box border border-base-300 overflow-hidden"
      />
    </Layouts.app>
    """
  end

  @impl true
  def mount(%{"slug" => slug}, _session, socket) do
    scope = socket.assigns.current_scope

    case Library.get_artifact_by_slug(scope, slug) do
      {:ok, artifact} ->
        if connected?(socket), do: Library.subscribe_artifact(scope, artifact.id)

        {:ok,
         socket
         |> assign(org_slug: scope.org.slug)
         |> assign_artifact(artifact)}

      {:error, _} ->
        {:ok,
         socket
         |> put_flash(:error, "That artifact doesn't exist or you can't see it.")
         |> push_navigate(to: ~p"/o/#{scope.org.slug}")}
    end
  end

  @impl true
  def handle_info({:artifact_version, %{artifact_id: id}}, socket) do
    case Library.get_artifact(socket.assigns.current_scope, id) do
      {:ok, artifact} -> {:noreply, assign_artifact(socket, artifact)}
      {:error, _} -> {:noreply, push_navigate(socket, to: ~p"/o/#{socket.assigns.org_slug}")}
    end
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
end
