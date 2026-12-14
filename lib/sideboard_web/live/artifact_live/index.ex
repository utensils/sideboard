defmodule SideboardWeb.ArtifactLive.Index do
  use SideboardWeb, :live_view

  import SideboardWeb.ArtifactComponents
  import SideboardWeb.McpSetupComponents, only: [mcp_setup: 1]

  alias Sideboard.{Library, Policy}
  alias Sideboard.Library.Folder
  alias SideboardWeb.McpSetupComponents

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app
      flash={@flash}
      current_scope={@current_scope}
      user_orgs={@user_orgs}
      active={is_nil(@folder) && is_nil(@tag) && :library}
      wide
    >
      <:sidebar>
        <div id="library-sidebar" class="flex flex-col gap-0.5">
          <div class="sb-section flex items-center">
            Folders
            <label
              :if={@can_write}
              for="new-folder-name"
              class="ml-auto cursor-pointer hover:text-base-content"
              aria-label="New folder"
              title="New folder"
            >
              <.icon name="hero-plus-micro" class="size-4" />
            </label>
          </div>
          <.folder_tree children={@children} parent_id={nil} current={@folder} org_slug={@org_slug} />
          <p :if={@children == %{}} class="px-2.5 py-1 text-xs text-base-content/60">
            No folders yet
          </p>
          <.form
            :if={@can_write}
            for={@folder_form}
            id="new-folder-form"
            phx-submit="create_folder"
            class="mt-1 flex gap-1 items-start"
          >
            <div class="flex-1">
              <.input
                field={@folder_form[:name]}
                id="new-folder-name"
                placeholder={if @folder, do: "New folder in #{@folder.name}", else: "New folder"}
                class="input input-sm w-full bg-transparent border-dashed focus:bg-base-100 focus:border-solid"
              />
            </div>
            <button class="btn btn-sm btn-ghost btn-square" aria-label="Create folder">
              <.icon name="hero-folder-plus-micro" class="size-4" />
            </button>
          </.form>

          <div class="sb-section">Tags</div>
          <div class="flex flex-wrap gap-1.5 px-2">
            <.link
              :for={tag <- @tags}
              patch={~p"/o/#{@org_slug}?#{[tag: tag.name]}"}
              class={[
                "rounded-full px-2.5 py-1 text-xs font-semibold transition-colors",
                if(@tag && String.downcase(@tag) == String.downcase(tag.name),
                  do: "menu-active bg-primary text-primary-content",
                  else: "bg-base-300/70 text-base-content/75 hover:bg-base-300"
                )
              ]}
            >
              #{tag.name}
            </.link>
          </div>
          <p :if={@tags == []} class="px-2.5 py-1 text-xs text-base-content/60">No tags yet</p>
        </div>
      </:sidebar>

      <div class="flex flex-wrap items-center gap-3">
        <form
          id="search-form"
          phx-change="search"
          phx-submit="search"
          role="search"
          class="w-full sm:w-auto sm:flex-1 sm:max-w-xl"
        >
          <label class="input w-full bg-base-100">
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
        <div class="flex-1" />
        <.link
          :if={Sideboard.Policy.can?(@current_scope, :manage_members) && !@current_scope.org.personal}
          navigate={~p"/o/#{@org_slug}/settings/members"}
          class="btn btn-outline"
        >
          <.icon name="hero-user-plus-micro" class="size-4" /> Invite
        </.link>
        <.link :if={@can_write} navigate={~p"/o/#{@org_slug}/connections"} class="btn btn-primary">
          <.icon name="hero-sparkles-micro" class="size-4" /> Connect an agent
        </.link>
      </div>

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
        class="grid gap-5 grid-cols-[repeat(auto-fill,minmax(250px,1fr))]"
      >
        <div id="artifacts-empty" class="hidden only:block col-span-full">
          <.onboarding
            :if={@q == "" && is_nil(@folder) && is_nil(@tag)}
            mcp_url={@mcp_url}
            mcp_client={@mcp_client}
            scope={@current_scope}
            can_write={@can_write}
          />
          <div
            :if={@q != "" || @folder || @tag}
            class="sb-card border-dashed py-16 px-6 text-center space-y-2"
          >
            <.icon name="hero-document-magnifying-glass" class="size-10 text-base-content/40" />
            <h2 class="font-display text-xl font-semibold">Nothing here yet</h2>
            <p class="text-sm text-base-content/65 max-w-md mx-auto">
              {if @q != "",
                do: "No artifacts match that search. Try fewer words.",
                else: "Ask an agent to publish into this folder or tag, or move artifacts here."}
            </p>
          </div>
        </div>
        <article
          :for={{id, artifact} <- @streams.artifacts}
          id={id}
          class="group relative sb-card overflow-hidden flex flex-col transition hover:-translate-y-0.5 hover:shadow-[0_14px_34px_-16px_rgb(25_26_44/0.28)]"
        >
          <.artifact_thumb artifact={artifact} />
          <div class="p-4 pt-3.5 flex flex-col gap-1.5 flex-1">
            <span :if={folder_name(@folders, artifact)} class="text-xs text-base-content/60">
              {folder_name(@folders, artifact)}
            </span>
            <.link
              navigate={~p"/o/#{@org_slug}/a/#{artifact.slug}"}
              class="font-display text-[17px] font-semibold leading-snug after:absolute after:inset-0"
            >
              {artifact.title}
            </.link>
            <p :if={artifact.description} class="text-sm text-base-content/65 line-clamp-2">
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
                  class="bg-accent text-accent-content rounded-sm px-0.5"
                >{text}</mark><span :if={kind == :text}>{text}</span>
              <% end %>
            </p>
            <div class="relative z-10"><.tag_list tags={artifact.tags} org_slug={@org_slug} /></div>
            <div class="mt-auto pt-2 flex items-center gap-2 text-xs text-base-content/60">
              <span class="badge badge-sm badge-soft badge-primary font-semibold">
                v{artifact.current_version_number}
              </span>
              <span>updated {time_ago(artifact.updated_at)}</span>
              <span
                :if={artifact.visibility == :public_link}
                class="ml-auto inline-flex items-center gap-1 text-success"
              >
                <.icon name="hero-link-micro" class="size-3.5" /> Shared
              </span>
            </div>
          </div>
        </article>
      </div>
      <nav
        :if={@q != "" && (@page > 1 || @next_page)}
        aria-label="Search pages"
        class="mt-6 flex items-center justify-center gap-4"
      >
        <.link
          :if={@page > 1}
          id="previous-page"
          class="btn btn-outline"
          patch={~p"/o/#{@org_slug}?#{Map.put(@filters, "page", @page - 1)}"}
        >Previous</.link>
        <span>Page {@page}</span>
        <.link
          :if={@next_page}
          id="next-page"
          class="btn btn-outline"
          patch={~p"/o/#{@org_slug}?#{Map.put(@filters, "page", @next_page)}"}
        >Next</.link>
      </nav>
    </Layouts.app>
    """
  end

  attr :mcp_url, :string, required: true
  attr :mcp_client, :atom, required: true
  attr :scope, :any, required: true
  attr :can_write, :boolean, required: true

  defp onboarding(assigns) do
    ~H"""
    <div id="onboarding" class="max-w-3xl space-y-4 py-4">
      <div class="flex items-center mb-2">
        <.avatar name="You" size="lg" class="ring-4 ring-base-200" />
        <.avatar name="Agent" kind={:agent} size="lg" class="-ml-2 ring-4 ring-base-200" />
      </div>
      <h2 class="font-display text-3xl font-bold tracking-tight">Welcome to your workspace</h2>
      <p :if={!@can_write} id="reviewer-onboarding" class="text-base-content/65 max-w-xl">
        Your team’s plans will appear here when an editor publishes one. Open a plan to read it,
        select a passage to leave feedback, or reply to an existing comment.
      </p>
      <p :if={@can_write} class="text-base-content/65 max-w-xl">
        Agents publish reports, explainers and dashboards here. You and your team review,
        comment and edit them together.
      </p>

      <ol :if={@can_write} class="space-y-4 pt-2">
        <li class="sb-card p-6 flex gap-4 ring-4 ring-primary/10 border-primary/40">
          <span class="grid place-items-center size-9 rounded-xl bg-primary text-primary-content font-display font-bold shrink-0">
            1
          </span>
          <div class="flex-1 min-w-0 space-y-3">
            <div>
              <h3 class="font-display text-xl font-semibold">Connect an agent</h3>
              <p class="text-sm text-base-content/65">
                Add Sideboard as an MCP server. Your agent signs in as you, and you approve what it can do.
              </p>
            </div>
            <.mcp_setup id="onboarding-mcp" mcp_url={@mcp_url} client={@mcp_client} />
            <p class="text-sm text-base-content/65">
              Other clients: add a remote MCP server with the URL <code class="font-mono text-base-content">{@mcp_url}</code>.
              Prefer a token? <.link
                navigate={~p"/o/#{@scope.org.slug}/tokens"}
                class="link link-primary"
              >Create an API token</.link>.
            </p>
          </div>
        </li>
        <li class="sb-card p-6 flex gap-4">
          <span class="grid place-items-center size-9 rounded-xl bg-agent-soft text-agent-ink font-display font-bold shrink-0">
            2
          </span>
          <div class="flex-1 min-w-0 space-y-3">
            <div>
              <h3 class="font-display text-xl font-semibold">Ask it to publish something</h3>
              <p class="text-sm text-base-content/65">It shows up here as soon as it's saved.</p>
            </div>
            <p class="rounded-xl bg-base-200 px-4 py-3 text-sm">
              “Summarize this week's support tickets as a Sideboard artifact, with a chart of volume by topic.”
            </p>
          </div>
        </li>
        <li
          :if={Policy.can?(@scope, :manage_members)}
          class="sb-card p-6 flex flex-wrap items-center gap-4"
        >
          <span class="grid place-items-center size-9 rounded-xl bg-success/15 text-success font-display font-bold shrink-0">
            3
          </span>
          <div class="flex-1 min-w-[14rem]">
            <h3 class="font-display text-xl font-semibold">Bring your team</h3>
            <p class="text-sm text-base-content/65">
              {if @scope.org.personal,
                do: "Create a shared workspace for your team’s plans.",
                else: "Invite teammates to review and comment in this workspace."}
            </p>
          </div>
          <.link :if={@scope.org.personal} navigate={~p"/orgs/new"} class="btn btn-outline">Create a team workspace</.link>
          <.link
            :if={!@scope.org.personal}
            id="onboarding-invite"
            navigate={~p"/o/#{@scope.org.slug}/settings/members"}
            class="btn btn-outline"
          >Invite teammates</.link>
        </li>
      </ol>
    </div>
    """
  end

  attr :children, :map, required: true
  attr :parent_id, :any, required: true
  attr :current, :any, required: true
  attr :org_slug, :string, required: true
  attr :depth, :integer, default: 0

  defp folder_tree(assigns) do
    ~H"""
    <%= for folder <- Map.get(@children, @parent_id, []) do %>
      <.link
        patch={~p"/o/#{@org_slug}?#{[folder: folder.id]}"}
        class={["sb-nav", @current && @current.id == folder.id && "menu-active"]}
        style={"padding-left: #{0.625 + @depth * 1.25}rem"}
      >
        <.icon
          name={if @current && @current.id == folder.id, do: "hero-folder-open", else: "hero-folder"}
          class="size-[18px]"
        />
        <span class="truncate">{folder.name}</span>
      </.link>
      <.folder_tree
        :if={Map.has_key?(@children, folder.id)}
        children={@children}
        parent_id={folder.id}
        current={@current}
        org_slug={@org_slug}
        depth={@depth + 1}
      />
    <% end %>
    """
  end

  @impl true
  def mount(_params, _session, socket) do
    scope = socket.assigns.current_scope

    if connected?(socket), do: Library.subscribe_library(scope)

    {:ok,
     socket
     |> assign(
       page_title: scope.org.name,
       org_slug: scope.org.slug,
       can_write: Policy.can?(scope, :write),
       mcp_url: SideboardMCP.resource_url(),
       mcp_client: :claude
     )
     |> assign_folders()
     |> assign(:tags, Library.list_tags(scope))
     |> assign_folder_form()}
  end

  @impl true
  def handle_params(params, _url, socket) do
    {:noreply, socket |> assign(:filters, params) |> load_artifacts()}
  end

  @impl true
  def handle_info(:library_changed, socket) do
    {:noreply,
     socket
     |> assign_folders()
     |> assign(:tags, Library.list_tags(socket.assigns.current_scope))
     |> load_artifacts()}
  end

  defp load_artifacts(socket) do
    params = socket.assigns.filters
    scope = socket.assigns.current_scope
    folder = Enum.find(socket.assigns.folders, &(to_string(&1.id) == params["folder"]))
    tag = if params["tag"] not in [nil, ""], do: params["tag"]
    q = params["q"] |> to_string() |> String.trim() |> String.slice(0, 200)
    folder_id = folder && folder.id

    page = page_number(params["page"])

    {artifacts, snippets, count, next_page} =
      if q == "" do
        artifacts = Library.list_artifacts(scope, folder_id: folder_id, tag: tag)
        {artifacts, %{}, length(artifacts), nil}
      else
        result =
          Library.search_artifacts_page(scope, q,
            page: page,
            folder_id: folder_id,
            tags: List.wrap(tag),
            limit: 50,
            highlight: true
          )

        {Enum.map(result.results, &elem(&1, 0)),
         Map.new(result.results, fn {a, snippet} -> {a.id, snippet} end), result.total,
         result.next_page}
      end

    socket
    |> assign(
      folder: folder,
      tag: tag,
      q: q,
      snippets: snippets,
      count: count,
      page: page,
      next_page: next_page
    )
    |> stream(:artifacts, artifacts, reset: true)
  end

  @impl true
  def handle_event("select_mcp_client", %{"client" => client}, socket) do
    {:noreply, assign(socket, :mcp_client, McpSetupComponents.parse_client(client))}
  end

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

  defp page_number(value) when is_binary(value) and byte_size(value) <= 10 do
    case Integer.parse(value) do
      {page, ""} when page > 0 -> page
      _ -> 1
    end
  end

  defp page_number(_), do: 1

  defp assign_folders(socket) do
    folders = Library.list_folders(socket.assigns.current_scope)
    assign(socket, folders: folders, children: Enum.group_by(folders, & &1.parent_id))
  end

  defp assign_folder_form(socket) do
    assign(socket, :folder_form, to_form(Library.change_folder(%Folder{})))
  end

  defp folder_name(folders, artifact) do
    Enum.find_value(folders, fn f -> f.id == artifact.folder_id && f.name end)
  end

  defp heading(%Folder{name: name}, _tag, _org), do: name
  defp heading(nil, tag, _org) when is_binary(tag), do: "##{tag}"
  defp heading(nil, nil, org_name), do: org_name
end
