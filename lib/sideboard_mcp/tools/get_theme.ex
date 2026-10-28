defmodule SideboardMCP.Tools.GetTheme do
  @moduledoc """
  Returns this workspace's design tokens (CSS custom properties for colors,
  fonts, radii and spacing, with light and dark color sets), a ready-made
  `css` block to paste at the top of an artifact's `<style>`, and the CDN
  hosts artifacts may load scripts, styles and images from. Use the
  `var(--sb-…)` properties instead of hard-coded colors and fonts.
  """
  use Anubis.Server.Component,
    type: :tool,
    annotations: %{"readOnlyHint" => true, "openWorldHint" => false}

  alias Sideboard.Themes
  alias SideboardMCP.Reply

  schema do
  end

  @doc "The `Sideboard.Policy` action this tool needs."
  def required_action, do: :read

  @impl true
  def execute(_params, frame) do
    Reply.authorized(frame, required_action(), fn scope ->
      {:ok, theme} = Themes.get_theme(scope)

      Reply.ok(frame, %{
        tokens: theme,
        css: Themes.css(theme),
        cdn_allowlist: scope.org.cdn_allowlist,
        usage:
          "Paste `css` into your <style>, then use var(--sb-color-text), var(--sb-font-sans), " <>
            "var(--sb-space-4), var(--sb-chart-1) and so on. Dark mode is handled by the " <>
            "prefers-color-scheme block."
      })
    end)
  end
end
