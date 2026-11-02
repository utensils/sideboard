defmodule SideboardWeb.Layouts do
  @moduledoc """
  This module holds layouts and related functionality
  used by your application.
  """
  use SideboardWeb, :html

  # Embed all files in layouts/* within this module.
  # The default root.html.heex file contains the HTML
  # skeleton of your application, namely HTML headers
  # and other static content.
  embed_templates "layouts/*"

  @doc """
  Renders the app layout.

  Inside a workspace (`current_scope.org` set) pages get the workspace
  sidebar: switcher, navigation, the page's own `:sidebar` slot and the
  person's menu. `compact` folds the sidebar into a rail so a document can
  use the whole window. Outside a workspace there is a slim top bar.

  ## Examples

      <Layouts.app flash={@flash} current_scope={@current_scope} user_orgs={@user_orgs} wide>
        <h1>Content</h1>
      </Layouts.app>

  """
  attr :flash, :map, required: true, doc: "the map of flash messages"

  attr :current_scope, :map,
    default: nil,
    doc: "the current [scope](https://phoenix.hexdocs.pm/scopes.html)"

  attr :user_orgs, :list, default: [], doc: "`{org, role}` tuples for the org switcher"
  attr :wide, :boolean, default: false, doc: "use the full width instead of a reading column"
  attr :compact, :boolean, default: false, doc: "fold the sidebar to a rail; no page padding"
  attr :active, :atom, default: nil, doc: "the sidebar item to mark as current"

  slot :sidebar, doc: "page-specific navigation shown in the workspace sidebar"
  slot :inner_block, required: true

  def app(%{current_scope: %{org: %{}}} = assigns) do
    ~H"""
    <div class={["drawer", !@compact && "lg:drawer-open"]}>
      <input id="app-drawer" type="checkbox" class="drawer-toggle" aria-label="Show navigation" />
      <div class="drawer-content flex min-h-screen">
        <nav
          :if={@compact}
          aria-label="Workspace"
          class="hidden lg:flex w-16 shrink-0 flex-col items-center gap-1.5 py-3.5 border-r border-base-300"
        >
          <.link navigate={~p"/o/#{@current_scope.org.slug}"} aria-label="Workspace home" class="mb-2">
            <.logo class="size-8" />
          </.link>
          <label for="app-drawer" class="btn btn-ghost btn-square" aria-label="Show navigation">
            <.icon name="hero-bars-3" class="size-5" />
          </label>
          <.link
            navigate={~p"/o/#{@current_scope.org.slug}"}
            class="btn btn-ghost btn-square"
            aria-label="All artifacts"
          >
            <.icon name="hero-squares-2x2" class="size-5" />
          </.link>
          <div class="flex-1" />
          <.avatar
            name={Sideboard.Orgs.display_name(@current_scope.user)}
            src={@current_scope.user.avatar_url}
          />
        </nav>

        <div class="flex-1 min-w-0 flex flex-col">
          <header class="lg:hidden flex items-center gap-2 px-3 h-14 border-b border-base-300 bg-base-100">
            <label for="app-drawer" class="btn btn-ghost btn-square" aria-label="Show navigation">
              <.icon name="hero-bars-3" class="size-5" />
            </label>
            <.link navigate={~p"/o/#{@current_scope.org.slug}"}><.logo wordmark /></.link>
          </header>

          <main class={main_class(@compact, @wide)}>
            <div
              :if={!@compact}
              class={["mx-auto space-y-6", if(@wide, do: "max-w-7xl", else: "max-w-3xl")]}
            >
              {render_slot(@inner_block)}
            </div>
            <%= if @compact do %>
              {render_slot(@inner_block)}
            <% end %>
          </main>
        </div>
      </div>

      <div class="drawer-side z-40">
        <label for="app-drawer" class="drawer-overlay" aria-label="Hide navigation"></label>
        <.sidebar scope={@current_scope} orgs={@user_orgs} active={@active}>
          {render_slot(@sidebar)}
        </.sidebar>
      </div>
    </div>

    <.flash_group flash={@flash} />
    """
  end

  def app(assigns) do
    ~H"""
    <header class="flex items-center gap-2 px-4 sm:px-6 h-16">
      <.link navigate={~p"/"} class="flex-1"><.logo wordmark /></.link>
      <.theme_toggle />
      <.user_menu :if={@current_scope && @current_scope.user} scope={@current_scope} />
      <%= if !(@current_scope && @current_scope.user) do %>
        <.link navigate={~p"/users/log-in"} class="btn btn-ghost btn-sm">Log in</.link>
        <.link navigate={~p"/users/register"} class="btn btn-primary btn-sm">Sign up</.link>
      <% end %>
    </header>

    <main class={["px-4 sm:px-6 lg:px-8", if(@wide, do: "py-6", else: "py-10 sm:py-14")]}>
      <div class={["mx-auto space-y-6", if(@wide, do: "max-w-7xl", else: "max-w-2xl")]}>
        {render_slot(@inner_block)}
      </div>
    </main>

    <.flash_group flash={@flash} />
    """
  end

  defp main_class(true, _wide), do: "flex-1 min-h-0 flex flex-col"
  defp main_class(false, true), do: "flex-1 px-4 sm:px-8 py-6 sm:py-8"
  defp main_class(false, false), do: "flex-1 px-4 sm:px-8 py-8 sm:py-12"

  @doc """
  The sign-in layout: the form on the left and the brand panel on the right.
  """
  attr :flash, :map, required: true
  attr :current_scope, :map, default: nil
  slot :inner_block, required: true

  def auth(assigns) do
    ~H"""
    <div class="min-h-screen flex bg-base-100">
      <div class="flex-1 flex flex-col px-6 sm:px-10 py-6">
        <div class="flex items-center justify-between">
          <.link navigate={~p"/"}><.logo wordmark /></.link>
          <.theme_toggle />
        </div>
        <main class="flex-1 flex items-center justify-center py-10">
          <div class="w-full max-w-sm space-y-6">
            {render_slot(@inner_block)}
          </div>
        </main>
      </div>
      <.brand_panel />
    </div>
    <.flash_group flash={@flash} />
    """
  end

  # Illustrative only: shows what Sideboard is about on the sign-in pages.
  defp brand_panel(assigns) do
    ~H"""
    <aside
      aria-hidden="true"
      class="hidden lg:flex flex-1 relative overflow-hidden bg-primary text-primary-content items-center justify-center p-12"
    >
      <svg viewBox="0 0 32 32" class="absolute -right-36 -bottom-40 size-[560px] opacity-15">
        <rect x="11" y="3" width="18" height="22" rx="6" fill="currentColor" />
        <rect x="3" y="7" width="18" height="22" rx="6" fill="currentColor" />
      </svg>
      <div class="relative w-full max-w-md space-y-5">
        <h2 class="font-display text-4xl font-bold leading-[1.08] tracking-tight mb-8">
          Your agents make the first draft. Your team makes it right.
        </h2>
        <div class="mr-14 flex gap-3 rounded-2xl bg-base-100 text-base-content p-4 shadow-2xl shadow-black/20 text-sm">
          <.avatar name="Agent" kind={:agent} />
          <p>
            <strong>Claude</strong>
            published <span class="font-semibold text-primary">Launch plan v3</span>
            <span class="block text-base-content/60">Two sections rewritten from comments</span>
          </p>
        </div>
        <div class="ml-14 flex gap-3 rounded-2xl bg-base-100 text-base-content p-4 shadow-2xl shadow-black/20 text-sm">
          <.avatar name="Jo Lee" />
          <p>
            <strong>Jo</strong>
            commented on
            <span class="bg-accent text-accent-content rounded px-0.5">pricing table</span>
            <span class="block text-base-content/60">“Can we show annual first?”</span>
          </p>
        </div>
        <div class="mr-24 flex items-center gap-3 rounded-2xl bg-base-100 text-base-content p-4 shadow-2xl shadow-black/20 text-sm">
          <.avatar name="Agent" kind={:agent} />
          <p>
            <strong>Claude</strong>
            replied · <span class="font-semibold text-success">Resolved in v4</span>
          </p>
        </div>
      </div>
    </aside>
    """
  end

  attr :scope, :map, required: true
  attr :orgs, :list, required: true
  attr :active, :atom, default: nil
  slot :inner_block

  defp sidebar(assigns) do
    ~H"""
    <nav
      aria-label="Workspace"
      class="w-64 min-h-full bg-base-200 border-r border-base-300 px-3 py-3.5 flex flex-col gap-0.5"
    >
      <.link navigate={~p"/o/#{@scope.org.slug}"} class="px-1.5 pb-3.5">
        <.logo wordmark class="size-7" />
      </.link>
      <.org_switcher scope={@scope} orgs={@orgs} />

      <.link
        navigate={~p"/o/#{@scope.org.slug}"}
        class={["sb-nav", @active == :library && "menu-active"]}
      >
        <.icon name="hero-squares-2x2" class="size-[18px]" /> All artifacts
      </.link>

      {render_slot(@inner_block)}

      <div class="flex-1 min-h-6" />

      <.link
        navigate={~p"/o/#{@scope.org.slug}/connections"}
        class={["sb-nav", @active == :agents && "menu-active"]}
      >
        <.avatar name="Agents" kind={:agent} size="xs" /> Connected agents
      </.link>
      <.link
        navigate={~p"/o/#{@scope.org.slug}/tokens"}
        class={["sb-nav", @active == :tokens && "menu-active"]}
      >
        <.icon name="hero-key" class="size-[18px]" /> API tokens
      </.link>
      <.link
        :if={Sideboard.Policy.can?(@scope, :manage_members)}
        navigate={~p"/o/#{@scope.org.slug}/settings"}
        class={["sb-nav", @active == :settings && "menu-active"]}
      >
        <.icon name="hero-cog-6-tooth" class="size-[18px]" /> Workspace settings
      </.link>

      <div class="mt-2 pt-2 border-t border-base-300 flex items-center gap-1">
        <.user_menu scope={@scope} full />
      </div>
    </nav>
    """
  end

  attr :scope, :map, required: true
  attr :orgs, :list, required: true

  defp org_switcher(assigns) do
    ~H"""
    <div class="dropdown w-full mb-3">
      <div
        tabindex="0"
        role="button"
        id="org-switcher"
        class="flex items-center gap-2.5 w-full p-2 rounded-xl bg-base-100 border border-base-300 cursor-pointer hover:border-base-content/20 transition-colors"
      >
        <.org_badge org={@scope.org} />
        <span class="flex-1 min-w-0">
          <span class="block truncate text-sm font-semibold">{@scope.org.name}</span>
          <span class="block text-xs text-base-content/60">
            {if @scope.org.personal, do: "Personal", else: "Team"} · {@scope.role}
          </span>
        </span>
        <.icon name="hero-chevron-up-down-micro" class="size-4 opacity-60" />
      </div>
      <ul
        tabindex="0"
        class="dropdown-content menu bg-base-100 rounded-box z-50 mt-2 w-64 p-2 shadow-xl border border-base-300"
      >
        <li class="menu-title">Workspaces</li>
        <li :for={{org, role} <- @orgs}>
          <.link navigate={~p"/o/#{org.slug}"} class={org.id == @scope.org.id && "menu-active"}>
            <.org_badge org={org} size="size-6 text-[11px] rounded-md" />
            <span class="truncate flex-1">{org.name}</span>
            <span class="text-xs opacity-60">{role}</span>
          </.link>
        </li>
        <li class="border-t border-base-300 mt-1 pt-1">
          <.link navigate={~p"/orgs/new"}>
            <.icon name="hero-plus-micro" class="size-4" /> New team workspace
          </.link>
        </li>
      </ul>
    </div>
    """
  end

  attr :org, :map, required: true
  attr :size, :string, default: "size-8 text-sm rounded-[9px]"

  defp org_badge(assigns) do
    ~H"""
    <span class={[
      "grid place-items-center shrink-0 font-bold text-white",
      @size,
      if(@org.personal, do: "bg-[#7c5cfa]", else: "bg-[#0ea5a4]")
    ]}>
      {@org.name |> String.first() |> String.upcase()}
    </span>
    """
  end

  attr :scope, :map, required: true
  attr :full, :boolean, default: false, doc: "show the name beside the avatar"

  defp user_menu(assigns) do
    ~H"""
    <div class={["dropdown dropdown-end", @full && "dropdown-top w-full"]}>
      <div
        tabindex="0"
        role="button"
        id="user-menu"
        class={[
          "flex items-center gap-2.5 rounded-lg cursor-pointer hover:bg-base-300/60",
          if(@full, do: "w-full p-2", else: "p-1")
        ]}
      >
        <.avatar name={Sideboard.Orgs.display_name(@scope.user)} src={@scope.user.avatar_url} />
        <span :if={@full} class="flex-1 min-w-0 truncate text-sm font-semibold">
          {Sideboard.Orgs.display_name(@scope.user)}
        </span>
        <.icon :if={@full} name="hero-ellipsis-horizontal-micro" class="size-4 opacity-60" />
      </div>
      <ul
        tabindex="0"
        class="dropdown-content menu bg-base-100 rounded-box z-50 my-2 w-60 p-2 shadow-xl border border-base-300"
      >
        <li class="menu-title truncate">{@scope.user.email}</li>
        <li class="px-3 py-1.5"><.theme_toggle /></li>
        <li><.link navigate={~p"/users/settings"}>Account settings</.link></li>
        <li><.link href={~p"/users/log-out"} method="delete">Log out</.link></li>
      </ul>
    </div>
    """
  end

  @doc """
  GitHub and Google sign-in buttons.
  """
  def social_logins(assigns) do
    ~H"""
    <div class="space-y-2">
      <.link href={~p"/auth/github"} class="btn btn-outline w-full" id="login-github">
        <svg viewBox="0 0 24 24" class="size-[18px] fill-current" aria-hidden="true">
          <path d="M12 .5a11.5 11.5 0 0 0-3.6 22.4c.6.1.8-.3.8-.6v-2c-3.2.7-3.9-1.4-3.9-1.4-.5-1.3-1.3-1.7-1.3-1.7-1-.7.1-.7.1-.7 1.2.1 1.8 1.2 1.8 1.2 1 1.8 2.8 1.3 3.5 1 .1-.8.4-1.3.8-1.6-2.6-.3-5.3-1.3-5.3-5.7 0-1.3.4-2.3 1.2-3.1-.1-.3-.5-1.5.1-3.1 0 0 1-.3 3.2 1.2a11 11 0 0 1 5.8 0c2.2-1.5 3.2-1.2 3.2-1.2.6 1.6.2 2.8.1 3.1.8.8 1.2 1.9 1.2 3.1 0 4.4-2.7 5.4-5.3 5.7.4.4.8 1.1.8 2.2v3.3c0 .3.2.7.8.6A11.5 11.5 0 0 0 12 .5z" />
        </svg>
        Continue with GitHub
      </.link>
      <.link href={~p"/auth/google"} class="btn btn-outline w-full" id="login-google">
        <svg viewBox="0 0 24 24" class="size-[18px]" aria-hidden="true">
          <path
            fill="#4285F4"
            d="M23 12.3c0-.8-.1-1.6-.2-2.3H12v4.4h6.2a5.3 5.3 0 0 1-2.3 3.5v2.9h3.7c2.2-2 3.4-5 3.4-8.5z"
          />
          <path
            fill="#34A853"
            d="M12 23.5c3.1 0 5.7-1 7.6-2.8l-3.7-2.9c-1 .7-2.3 1.1-3.9 1.1-3 0-5.5-2-6.4-4.7H1.8v3a11.5 11.5 0 0 0 10.2 6.3z"
          />
          <path fill="#FBBC05" d="M5.6 14.2a6.9 6.9 0 0 1 0-4.4v-3H1.8a11.5 11.5 0 0 0 0 10.4z" />
          <path
            fill="#EA4335"
            d="M12 5c1.7 0 3.2.6 4.4 1.7l3.3-3.3A11.5 11.5 0 0 0 1.8 6.8l3.8 3C6.5 7 9 5 12 5z"
          />
        </svg>
        Continue with Google
      </.link>
    </div>
    """
  end

  @doc """
  The tabs across the workspace settings pages.
  """
  attr :org_slug, :string, required: true
  attr :current, :atom, required: true, values: [:general, :members, :theme]

  def settings_tabs(assigns) do
    ~H"""
    <nav role="tablist" class="flex gap-6 border-b border-base-300 text-sm font-semibold">
      <.link
        :for={
          {key, label, path} <- [
            {:general, "General", ~p"/o/#{@org_slug}/settings"},
            {:members, "Members", ~p"/o/#{@org_slug}/settings/members"},
            {:theme, "Artifact theme", ~p"/o/#{@org_slug}/settings/theme"}
          ]
        }
        role="tab"
        aria-selected={to_string(@current == key)}
        navigate={path}
        class={[
          "-mb-px pb-3 border-b-2 transition-colors",
          if(@current == key,
            do: "border-primary text-base-content",
            else: "border-transparent text-base-content/60 hover:text-base-content"
          )
        ]}
      >
        {label}
      </.link>
    </nav>
    """
  end

  @doc """
  Shows the flash group with standard titles and content.

  ## Examples

      <.flash_group flash={@flash} />
  """
  attr :flash, :map, required: true, doc: "the map of flash messages"
  attr :id, :string, default: "flash-group", doc: "the optional id of flash container"

  def flash_group(assigns) do
    ~H"""
    <div id={@id} aria-live="polite">
      <.flash kind={:info} flash={@flash} />
      <.flash kind={:error} flash={@flash} />

      <.flash
        id="client-error"
        kind={:error}
        title={gettext("We can't find the internet")}
        phx-disconnected={
          show(".phx-client-error #client-error")
          |> JS.remove_attribute("hidden", to: ".phx-client-error #client-error")
        }
        phx-connected={hide("#client-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {gettext("Attempting to reconnect")}
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>

      <.flash
        id="server-error"
        kind={:error}
        title={gettext("Something went wrong!")}
        phx-disconnected={
          show(".phx-server-error #server-error")
          |> JS.remove_attribute("hidden", to: ".phx-server-error #server-error")
        }
        phx-connected={hide("#server-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {gettext("Attempting to reconnect")}
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>
    </div>
    """
  end

  @doc """
  Provides dark vs light theme toggle based on themes defined in app.css.

  See <head> in root.html.heex which applies the theme before page load.
  """
  def theme_toggle(assigns) do
    ~H"""
    <div class="sb-segmented" role="group" aria-label="Theme">
      <button
        class="[[data-theme-source=system]_&]:bg-base-100 [[data-theme-source=system]_&]:text-base-content [[data-theme-source=system]_&]:shadow-xs"
        phx-click={JS.dispatch("phx:set-theme")}
        data-phx-theme="system"
        aria-label="Match system"
      >
        <.icon name="hero-computer-desktop-micro" class="size-4" />
      </button>
      <button
        class="[[data-theme-source=user][data-theme=light]_&]:bg-base-100 [[data-theme-source=user][data-theme=light]_&]:text-base-content [[data-theme-source=user][data-theme=light]_&]:shadow-xs"
        phx-click={JS.dispatch("phx:set-theme")}
        data-phx-theme="light"
        aria-label="Light"
      >
        <.icon name="hero-sun-micro" class="size-4" />
      </button>
      <button
        class="[[data-theme-source=user][data-theme=dark]_&]:bg-base-100 [[data-theme-source=user][data-theme=dark]_&]:text-base-content [[data-theme-source=user][data-theme=dark]_&]:shadow-xs"
        phx-click={JS.dispatch("phx:set-theme")}
        data-phx-theme="dark"
        aria-label="Dark"
      >
        <.icon name="hero-moon-micro" class="size-4" />
      </button>
    </div>
    """
  end
end
