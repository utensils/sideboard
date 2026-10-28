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
  Renders your app layout.

  This function is typically invoked from every template,
  and it often contains your application menu, sidebar,
  or similar.

  ## Examples

      <Layouts.app flash={@flash}>
        <h1>Content</h1>
      </Layouts.app>

  """
  attr :flash, :map, required: true, doc: "the map of flash messages"

  attr :current_scope, :map,
    default: nil,
    doc: "the current [scope](https://phoenix.hexdocs.pm/scopes.html)"

  attr :user_orgs, :list, default: [], doc: "`{org, role}` tuples for the org switcher"
  attr :wide, :boolean, default: false, doc: "use the full width instead of a reading column"

  slot :inner_block, required: true

  def app(assigns) do
    ~H"""
    <header class="navbar bg-base-100 border-b border-base-300 px-4 sm:px-6 gap-2">
      <div class="flex-1 flex items-center gap-3 min-w-0">
        <.link navigate={~p"/"} class="flex items-center gap-2 font-semibold tracking-tight shrink-0">
          <span class="inline-grid place-items-center size-7 rounded-lg bg-primary text-primary-content">
            <.icon name="hero-rectangle-stack-micro" class="size-4" />
          </span>
          <span class="hidden sm:inline">Sideboard</span>
        </.link>
        <.org_switcher
          :if={@current_scope && @current_scope.org}
          scope={@current_scope}
          orgs={@user_orgs}
        />
      </div>
      <div class="flex-none flex items-center gap-2">
        <.theme_toggle />
        <.user_menu :if={@current_scope && @current_scope.user} scope={@current_scope} />
        <%= if !(@current_scope && @current_scope.user) do %>
          <.link navigate={~p"/users/log-in"} class="btn btn-ghost btn-sm">Log in</.link>
          <.link navigate={~p"/users/register"} class="btn btn-primary btn-sm">Sign up</.link>
        <% end %>
      </div>
    </header>

    <main class={["px-4 sm:px-6 lg:px-8", if(@wide, do: "py-6", else: "py-12")]}>
      <div class={["mx-auto space-y-4", if(@wide, do: "max-w-7xl", else: "max-w-2xl")]}>
        {render_slot(@inner_block)}
      </div>
    </main>

    <.flash_group flash={@flash} />
    """
  end

  attr :scope, :map, required: true
  attr :orgs, :list, required: true

  defp org_switcher(assigns) do
    ~H"""
    <div class="dropdown">
      <div tabindex="0" role="button" class="btn btn-ghost btn-sm gap-1 max-w-56" id="org-switcher">
        <span class="truncate">{@scope.org.name}</span>
        <.icon name="hero-chevron-up-down-micro" class="size-4 opacity-60" />
      </div>
      <ul
        tabindex="0"
        class="dropdown-content menu bg-base-100 rounded-box z-20 mt-2 w-64 p-2 shadow-lg border border-base-300"
      >
        <li class="menu-title">Workspaces</li>
        <li :for={{org, role} <- @orgs}>
          <.link navigate={~p"/o/#{org.slug}"} class={org.id == @scope.org.id && "menu-active"}>
            <span class="truncate flex-1">{org.name}</span>
            <span class="badge badge-ghost badge-sm">{role}</span>
          </.link>
        </li>
        <li class="border-t border-base-300 mt-1 pt-1">
          <.link navigate={~p"/orgs/new"}><.icon name="hero-plus-micro" class="size-4" />
          New workspace</.link>
        </li>
        <li>
          <.link navigate={~p"/o/#{@scope.org.slug}/tokens"}>
            <.icon name="hero-key-micro" class="size-4" /> API tokens
          </.link>
        </li>
        <li>
          <.link navigate={~p"/o/#{@scope.org.slug}/connections"}>
            <.icon name="hero-link-micro" class="size-4" /> Connected agents
          </.link>
        </li>
        <li :if={Sideboard.Policy.can?(@scope, :manage_members)}>
          <.link navigate={~p"/o/#{@scope.org.slug}/settings"}>
            <.icon name="hero-cog-6-tooth-micro" class="size-4" /> Workspace settings
          </.link>
        </li>
      </ul>
    </div>
    """
  end

  attr :scope, :map, required: true

  defp user_menu(assigns) do
    ~H"""
    <div class="dropdown dropdown-end">
      <div
        tabindex="0"
        role="button"
        class="btn btn-ghost btn-circle avatar avatar-placeholder"
        id="user-menu"
      >
        <div class="bg-neutral text-neutral-content w-8 rounded-full">
          <img :if={@scope.user.avatar_url} src={@scope.user.avatar_url} alt="" />
          <span :if={!@scope.user.avatar_url} class="text-xs uppercase">{String.first(
            @scope.user.email
          )}</span>
        </div>
      </div>
      <ul
        tabindex="0"
        class="dropdown-content menu bg-base-100 rounded-box z-20 mt-2 w-56 p-2 shadow-lg border border-base-300"
      >
        <li class="menu-title truncate">{@scope.user.email}</li>
        <li><.link navigate={~p"/users/settings"}>Account settings</.link></li>
        <li><.link href={~p"/users/log-out"} method="delete">Log out</.link></li>
      </ul>
    </div>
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
    <div class="card relative flex flex-row items-center border-2 border-base-300 bg-base-300 rounded-full">
      <div class="absolute w-1/3 h-full rounded-full border-1 border-base-200 bg-base-100 brightness-200 left-0 [[data-theme=light]_&]:left-1/3 [[data-theme=dark]_&]:left-2/3 [[data-theme-source=system]_&]:!left-0 transition-[left]" />

      <button
        class="flex p-2 cursor-pointer w-1/3"
        phx-click={JS.dispatch("phx:set-theme")}
        data-phx-theme="system"
      >
        <.icon name="hero-computer-desktop-micro" class="size-4 opacity-75 hover:opacity-100" />
      </button>

      <button
        class="flex p-2 cursor-pointer w-1/3"
        phx-click={JS.dispatch("phx:set-theme")}
        data-phx-theme="light"
      >
        <.icon name="hero-sun-micro" class="size-4 opacity-75 hover:opacity-100" />
      </button>

      <button
        class="flex p-2 cursor-pointer w-1/3"
        phx-click={JS.dispatch("phx:set-theme")}
        data-phx-theme="dark"
      >
        <.icon name="hero-moon-micro" class="size-4 opacity-75 hover:opacity-100" />
      </button>
    </div>
    """
  end
end
