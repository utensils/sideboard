defmodule Sideboard.Themes do
  @moduledoc """
  Workspace design tokens: CSS custom properties artifacts opt into by pasting
  the generated CSS. Every workspace uses the defaults until themes become
  editable.
  """

  alias Sideboard.Accounts.Scope
  alias Sideboard.Policy

  @light %{
    "--sb-color-bg" => "#ffffff",
    "--sb-color-surface" => "#f7f7f8",
    "--sb-color-text" => "#1f2328",
    "--sb-color-muted" => "#5f6670",
    "--sb-color-border" => "#e3e5e8",
    "--sb-color-primary" => "#4f46e5",
    "--sb-color-primary-contrast" => "#ffffff",
    "--sb-color-accent" => "#0891b2",
    "--sb-color-success" => "#15803d",
    "--sb-color-warning" => "#b45309",
    "--sb-color-danger" => "#b91c1c",
    "--sb-chart-1" => "#4f46e5",
    "--sb-chart-2" => "#0891b2",
    "--sb-chart-3" => "#d97706",
    "--sb-chart-4" => "#db2777",
    "--sb-chart-5" => "#16a34a"
  }

  @dark %{
    "--sb-color-bg" => "#15171a",
    "--sb-color-surface" => "#1d2024",
    "--sb-color-text" => "#e6e8eb",
    "--sb-color-muted" => "#9aa1aa",
    "--sb-color-border" => "#2e3238",
    "--sb-color-primary" => "#818cf8",
    "--sb-color-primary-contrast" => "#11131a",
    "--sb-color-accent" => "#22d3ee",
    "--sb-color-success" => "#4ade80",
    "--sb-color-warning" => "#fbbf24",
    "--sb-color-danger" => "#f87171",
    "--sb-chart-1" => "#818cf8",
    "--sb-chart-2" => "#22d3ee",
    "--sb-chart-3" => "#fbbf24",
    "--sb-chart-4" => "#f472b6",
    "--sb-chart-5" => "#4ade80"
  }

  @shared %{
    "--sb-font-sans" =>
      ~s(ui-sans-serif, system-ui, -apple-system, "Segoe UI", Roboto, "Helvetica Neue", Arial, sans-serif),
    "--sb-font-serif" => ~s(ui-serif, Georgia, Cambria, "Times New Roman", serif),
    "--sb-font-mono" => ~s(ui-monospace, SFMono-Regular, Menlo, Consolas, monospace),
    "--sb-radius" => "10px",
    "--sb-radius-small" => "6px",
    "--sb-space-1" => "4px",
    "--sb-space-2" => "8px",
    "--sb-space-3" => "12px",
    "--sb-space-4" => "16px",
    "--sb-space-6" => "24px",
    "--sb-space-8" => "32px",
    "--sb-space-12" => "48px",
    "--sb-measure" => "68ch",
    "--sb-page-width" => "1080px"
  }

  @doc """
  The workspace's tokens: `shared` (fonts, radii, spacing) plus `light` and
  `dark` color sets.
  """
  def get_theme(%Scope{} = scope) do
    with :ok <- Policy.authorize(scope, :read) do
      {:ok, %{shared: @shared, light: @light, dark: @dark}}
    end
  end

  @doc """
  The tokens as CSS: light by default, dark under `prefers-color-scheme`.
  """
  def css(%{shared: shared, light: light, dark: dark}) do
    """
    :root {
    #{declarations(Map.merge(shared, light))}
    }
    @media (prefers-color-scheme: dark) {
      :root {
    #{declarations(dark, "    ")}
      }
    }
    """
  end

  defp declarations(tokens, indent \\ "  ") do
    tokens
    |> Enum.sort()
    |> Enum.map_join("\n", fn {name, value} -> "#{indent}#{name}: #{value};" end)
  end
end
