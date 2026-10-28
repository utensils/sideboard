defmodule SideboardWeb.ArtifactLive.Index do
  use SideboardWeb, :live_view

  import SideboardWeb.ArtifactComponents

  alias Sideboard.{Library, Policy}
  alias Sideboard.Library.Folder

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} user_orgs={@user_orgs} wide>
      <div class="flex flex-col md:flex-row gap-6">
        <aside class="md:w-60 shrink-0" id="library-sidebar">
          <ul class="menu menu-sm w-full p-0">
            <li>
              <.link
                patch={~p"/o/#{@org_slug}"}
                class={is_nil(@folder) && is_nil(@tag) && "menu-active"}
              >
                <.icon name="hero-squares-2x2-micro" class="size-4" /> All artifacts
              </.link>
            </li>
            <li class="menu-title mt-3">Folders</li>
            <.folder_tree
              children={@children}
              parent_id={nil}
              current={@folder}
              org_slug={@org_slug}
            />
            <li :if={@children == %{}} class="px-3 py-1 text-xs text-base-content/60">
              No folders yet
            </li>
            <li class="menu-title mt-3">Tags</li>
            <li :for={tag <- @tags}>
              <.link
                patch={~p"/o/#{@org_slug}?#{[tag: tag.name]}"}
                class={@tag && String.downcase(@tag) == String.downcase(tag.name) && "menu-active"}
              >
                <.icon name="hero-hashtag-micro" class="size-4" /> {tag.name}
              </.link>
            </li>
            <li :if={@tags == []} class="px-3 py-1 text-xs text-base-content/60">No tags yet</li>
          </ul>

          <.form
            :if={@can_write}
            for={@folder_form}
            id="new-folder-form"
            phx-submit="create_folder"
            class="mt-4 flex gap-1 items-start"
          >
            <div class="flex-1">
              <.input
                field={@folder_form[:name]}
                placeholder={if @folder, do: "New folder in #{@folder.name}", else: "New folder"}
                class="input input-sm w-full"
              />
            </div>
            <button class="btn btn-sm btn-ghost btn-square" aria-label="Create folder">
              <.icon name="hero-folder-plus-micro" class="size-4" />
            </button>
          </.form>
        </aside>

        <section class="flex-1 min-w-0 space-y-4">
          <form id="search-form" phx-change="search" phx-submit="search" role="search">
            <label class="input w-full">
              <.icon name="hero-magnifying-glass-micro" class="size-4 opacity-60" />
              <input
                type="search"
                name="q"
                value={@q}
                placeholder="Search titles, descriptions and text"
                phx-debounce="250"
                autocomplete="off"
              />
            </label>
          </form>

          <.header>
            {if @q != "",
              do: "Results for “#{@q}”",
              else: heading(@folder, @tag, @current_scope.org.name)}
            <:subtitle>
              {ngettext("1 artifact", "%{count} artifacts", @count)}
            </:subtitle>
          </.header>

          <div
            id="artifacts"
            phx-update="stream"
            class="grid gap-4 grid-cols-1 sm:grid-cols-2 xl:grid-cols-3"
          >
            <div
              id="artifacts-empty"
              class="hidden only:block col-span-full card bg-base-100 border border-base-300"
            >
              <div class="card-body items-center text-center py-16">
                <.icon name="hero-sparkles" class="size-10 text-primary" />
                <h2 class="card-title">No artifacts here yet</h2>
                <p class="text-base-content/70 max-w-md">
                  Connect an agent over MCP to publish artifacts into this workspace.
                </p>
              </div>
            </div>
            <div
              :for={{id, artifact} <- @streams.artifacts}
              id={id}
              class="card bg-base-100 border border-base-300 overflow-hidden hover:shadow-md transition-shadow"
            >
              <.link navigate={~p"/o/#{@org_slug}/a/#{artifact.slug}"} class="block">
                <.artifact_thumb artifact={artifact} />
              </.link>
              <div class="card-body p-4 gap-2">
                <.link
                  navigate={~p"/o/#{@org_slug}/a/#{artifact.slug}"}
                  class="card-title text-base leading-snug hover:underline"
                >
                  {artifact.title}
                </.link>
                <p :if={artifact.description} class="text-sm text-base-content/70 line-clamp-2">
                  {artifact.description}
                </p>
                <p
                  :if={@snippets[artifact.id] not in [nil, []]}
                  id={"snippet-#{artifact.id}"}
                  class="text-xs text-base-content/80 line-clamp-3"
                >
                  <%= for {kind, text} <- @snippets[artifact.id] do %>
                    <mark
                      :if={kind == :match}
                      class="bg-warning/40 text-inherit rounded-sm"
                    >{text}</mark><span :if={kind == :text}>{text}</span>
                  <% end %>
                </p>
                <.tag_list tags={artifact.tags} org_slug={@org_slug} />
                <p class="text-xs text-base-content/60">
                  v{artifact.current_version_number} · updated {time_ago(artifact.updated_at)}
                </p>
              </div>
            </div>
          </div>
        </section>
      </div>
    </Layouts.app>
    """
  end

  attr :children, :map, required: true
  attr :parent_id, :any, required: true
  attr :current, :any, required: true
  attr :org_slug, :string, required: true

  defp folder_tree(assigns) do
    ~H"""
    <li :for={folder <- Map.get(@children, @parent_id, [])}>
      <.link
        patch={~p"/o/#{@org_slug}?#{[folder: folder.id]}"}
        class={@current && @current.id == folder.id && "menu-active"}
      >
        <.icon name="hero-folder-micro" class="size-4" /> {folder.name}
      </.link>
      <ul :if={Map.has_key?(@children, folder.id)}>
        <.folder_tree
          children={@children}
          parent_id={folder.id}
          current={@current}
          org_slug={@org_slug}
        />
      </ul>
    </li>
    """
  end

  @impl true
  def mount(_params, _session, socket) do
    scope = socket.assigns.current_scope

    {:ok,
     socket
     |> assign(
       page_title: scope.org.name,
       org_slug: scope.org.slug,
       can_write: Policy.can?(scope, :write)
     )
     |> assign_folders()
     |> assign(:tags, Library.list_tags(scope))
     |> assign_folder_form()}
  end

  @impl true
  def handle_params(params, _url, socket) do
    scope = socket.assigns.current_scope
    folder = Enum.find(socket.assigns.folders, &(to_string(&1.id) == params["folder"]))
    tag = if params["tag"] not in [nil, ""], do: params["tag"]
    q = params["q"] |> to_string() |> String.trim() |> String.slice(0, 200)
    folder_id = folder && folder.id

    {artifacts, snippets} =
      if q == "" do
        {Library.list_artifacts(scope, folder_id: folder_id, tag: tag), %{}}
      else
        hits =
          Library.search_artifacts(scope, q,
            folder_id: folder_id,
            tags: List.wrap(tag),
            limit: 50,
            highlight: true
          )

        {Enum.map(hits, &elem(&1, 0)), Map.new(hits, fn {a, snippet} -> {a.id, snippet} end)}
      end

    {:noreply,
     socket
     |> assign(folder: folder, tag: tag, q: q, snippets: snippets, count: length(artifacts))
     |> stream(:artifacts, artifacts, reset: true)}
  end

  @impl true
  def handle_event("search", %{"q" => q}, socket) do
    params =
      [folder: socket.assigns.folder && socket.assigns.folder.id, tag: socket.assigns.tag, q: q]
      |> Enum.reject(fn {_k, v} -> v in [nil, ""] end)

    {:noreply, push_patch(socket, to: ~p"/o/#{socket.assigns.org_slug}?#{params}", replace: true)}
  end

  def handle_event("create_folder", %{"folder" => params}, socket) do
    scope = socket.assigns.current_scope
    params = Map.put(params, "parent_id", socket.assigns.folder && socket.assigns.folder.id)

    case Library.create_folder(scope, params) do
      {:ok, folder} ->
        {:noreply,
         socket
         |> assign_folders()
         |> assign_folder_form()
         |> push_patch(to: ~p"/o/#{socket.assigns.org_slug}?#{[folder: folder.id]}")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, :folder_form, to_form(changeset, action: :insert))}

      {:error, :forbidden} ->
        {:noreply, put_flash(socket, :error, "You can't create folders in this workspace.")}
    end
  end

  defp assign_folders(socket) do
    folders = Library.list_folders(socket.assigns.current_scope)
    assign(socket, folders: folders, children: Enum.group_by(folders, & &1.parent_id))
  end

  defp assign_folder_form(socket) do
    assign(socket, :folder_form, to_form(Library.change_folder(%Folder{})))
  end

  defp heading(%Folder{name: name}, _tag, _org), do: name
  defp heading(nil, tag, _org) when is_binary(tag), do: "##{tag}"
  defp heading(nil, nil, org_name), do: org_name
end
