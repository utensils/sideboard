defmodule SideboardWeb.ThemeLive.Edit do
  @moduledoc """
  Edits the workspace's design tokens with a live preview in light and dark.

  The preview applies the tokens as CSS custom properties in a `style`
  attribute. Only values that pass `Sideboard.Themes.validate/1` are ever
  applied, and HEEx escapes the attribute, so a token can't break out of it.
  """
  use SideboardWeb, :live_view

  alias Sideboard.Themes

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} user_orgs={@user_orgs} wide>
      <.header>
        Workspace settings
        <:subtitle>{@current_scope.org.name}</:subtitle>
      </.header>

      <div role="tablist" class="tabs tabs-border">
        <.link role="tab" navigate={~p"/o/#{@current_scope.org.slug}/settings"} class="tab">
          General
        </.link>
        <.link role="tab" navigate={~p"/o/#{@current_scope.org.slug}/settings/members"} class="tab">
          Members
        </.link>
        <.link role="tab" class="tab tab-active">Theme</.link>
      </div>

      <p class="text-sm text-base-content/70 mt-4 max-w-3xl">
        Agents read these tokens (with <code>get_theme</code>) and use them as CSS variables, so new and edited artifacts match your workspace. Existing artifacts keep the values they were written with.
      </p>

      <div class="grid gap-6 lg:grid-cols-[minmax(0,1fr)_minmax(0,1.2fr)] mt-4">
        <form id="theme-form" phx-change="preview" phx-submit="save" class="space-y-6">
          <fieldset :for={set <- [:light, :dark, :shared]} class="fieldset">
            <legend class="fieldset-legend capitalize">
              {if set == :shared, do: "Type, radius and spacing", else: "#{set} colors"}
            </legend>
            <div class={[
              "grid gap-x-4 gap-y-1",
              if(set == :shared, do: "grid-cols-1", else: "grid-cols-1 sm:grid-cols-2")
            ]}>
              <label :for={{name, value} <- Enum.sort(@tokens[set])} class="flex items-center gap-2">
                <input
                  :if={set != :shared}
                  type="color"
                  name={"theme[#{set}][#{name}]"}
                  value={value}
                  class="w-8 h-8 rounded cursor-pointer"
                />
                <input
                  :if={set == :shared}
                  type="text"
                  name={"theme[#{set}][#{name}]"}
                  value={value}
                  class="input input-sm flex-1"
                />
                <span class="text-xs font-mono">{String.replace_prefix(name, "--sb-", "")}</span>
              </label>
            </div>
          </fieldset>

          <ul :if={@errors != []} id="theme-errors" class="text-error text-sm">
            <li :for={{set, name, message} <- @errors}>{set} {name} {message}</li>
          </ul>

          <div class="flex gap-2">
            <button id="save-theme" class="btn btn-primary" disabled={@errors != []}>
              Save theme
            </button>
            <button
              id="reset-theme"
              type="button"
              class="btn btn-ghost"
              phx-click="reset"
              data-confirm="Put every token back to the default?"
            >
              Reset to defaults
            </button>
          </div>
        </form>

        <div class="grid gap-4 sm:grid-cols-2 self-start lg:sticky lg:top-4">
          <.preview :for={mode <- [:light, :dark]} id={"preview-#{mode}"} vars={vars(@tokens, mode)} />
        </div>
      </div>
    </Layouts.app>
    """
  end

  attr :id, :string, required: true
  attr :vars, :string, required: true

  defp preview(assigns) do
    ~H"""
    <div
      id={@id}
      style={@vars}
      class="rounded-box overflow-hidden border border-base-300"
    >
      <div style="background: var(--sb-color-bg); color: var(--sb-color-text); font-family: var(--sb-font-sans); padding: var(--sb-space-6);">
        <h3 style="font-family: var(--sb-font-serif); font-size: 1.4rem; margin: 0 0 var(--sb-space-2);">
          Quarterly report
        </h3>
        <p style="color: var(--sb-color-muted); margin: 0 0 var(--sb-space-4); font-size: .9rem;">
          Revenue grew in every region.
        </p>
        <div style="background: var(--sb-color-surface); border: 1px solid var(--sb-color-border); border-radius: var(--sb-radius); padding: var(--sb-space-4); margin-bottom: var(--sb-space-4);">
          <div style="display: flex; align-items: flex-end; gap: var(--sb-space-2); height: 80px;">
            <div
              :for={{n, h} <- [{1, 70}, {2, 45}, {3, 90}, {4, 30}, {5, 60}]}
              style={"flex: 1; height: #{h}%; background: var(--sb-chart-#{n}); border-radius: var(--sb-radius-small) var(--sb-radius-small) 0 0;"}
            >
            </div>
          </div>
        </div>
        <div style="display: flex; flex-wrap: wrap; gap: var(--sb-space-2); font-size: .8rem;">
          <span style="background: var(--sb-color-primary); color: var(--sb-color-primary-contrast); padding: var(--sb-space-1) var(--sb-space-3); border-radius: var(--sb-radius-small);">
            Primary
          </span>
          <span style="color: var(--sb-color-accent);">Accent</span>
          <span style="color: var(--sb-color-success);">Success</span>
          <span style="color: var(--sb-color-warning);">Warning</span>
          <span style="color: var(--sb-color-danger);">Danger</span>
          <code style="font-family: var(--sb-font-mono);">mono</code>
        </div>
      </div>
    </div>
    """
  end

  @impl true
  def mount(_params, _session, socket) do
    {:ok, theme} = Themes.get_theme(socket.assigns.current_scope)
    {:ok, assign(socket, page_title: "Theme", tokens: theme, errors: [])}
  end

  @impl true
  def handle_event("preview", %{"theme" => params}, socket) do
    case Themes.validate(params) do
      {:ok, tokens} ->
        {:noreply, assign(socket, tokens: merge(socket.assigns.tokens, tokens), errors: [])}

      {:error, errors} ->
        {:noreply, assign(socket, errors: errors)}
    end
  end

  def handle_event("save", %{"theme" => params}, socket) do
    case Themes.update_theme(socket.assigns.current_scope, params) do
      {:ok, theme} ->
        {:noreply,
         socket |> assign(tokens: theme, errors: []) |> put_flash(:info, "Theme saved.")}

      {:error, errors} when is_list(errors) ->
        {:noreply, assign(socket, errors: errors)}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "You can't change the theme.")}
    end
  end

  def handle_event("reset", _params, socket) do
    {:ok, theme} = Themes.reset_theme(socket.assigns.current_scope)
    {:noreply, socket |> assign(tokens: theme, errors: []) |> put_flash(:info, "Theme reset.")}
  end

  defp merge(current, tokens),
    do: Map.new(current, fn {set, t} -> {set, Map.merge(t, tokens[set])} end)

  # Only validated tokens reach here.
  defp vars(tokens, mode) do
    tokens.shared
    |> Map.merge(tokens[mode])
    |> Enum.sort()
    |> Enum.map_join(" ", fn {name, value} -> "#{name}: #{value};" end)
  end
end
