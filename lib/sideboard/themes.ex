defmodule Sideboard.Themes do
  @moduledoc """
  Workspace design tokens: CSS custom properties artifacts opt into by pasting
  the generated CSS. Workspaces start from the defaults below; admins can
  override any token (stored in `Sideboard.Themes.Theme`), but not add new
  ones, since the design guide documents this exact set.

  Values end up inside CSS (`css/1`, the editor's preview), so they are
  validated strictly: colors must be hex, other values a short run of
  characters that can't close a declaration or a block.
  """

  import Ecto.Query, warn: false

  alias Sideboard.Accounts.Scope
  alias Sideboard.{Policy, Repo}
  alias Sideboard.Themes.Theme

  # The Sunroom palette, matching the app: cobalt primary, tangerine accent
  # (the color the app uses for agents), friendly and bright. Text colors
  # keep at least 4.5:1 against bg and surface.
  @light %{
    "--sb-color-bg" => "#ffffff",
    "--sb-color-surface" => "#f6f6fa",
    "--sb-color-text" => "#191a2c",
    "--sb-color-muted" => "#5e6078",
    "--sb-color-border" => "#e5e5ee",
    "--sb-color-primary" => "#4a55f5",
    "--sb-color-primary-contrast" => "#ffffff",
    "--sb-color-accent" => "#c2560c",
    "--sb-color-success" => "#0e7a3d",
    "--sb-color-warning" => "#b45309",
    "--sb-color-danger" => "#c42b31",
    "--sb-chart-1" => "#4a55f5",
    "--sb-chart-2" => "#f2711c",
    "--sb-chart-3" => "#0ea5a4",
    "--sb-chart-4" => "#e8a100",
    "--sb-chart-5" => "#db2777"
  }

  @dark %{
    "--sb-color-bg" => "#111118",
    "--sb-color-surface" => "#1a1a24",
    "--sb-color-text" => "#ededf5",
    "--sb-color-muted" => "#a0a0b4",
    "--sb-color-border" => "#2b2b3a",
    "--sb-color-primary" => "#8790ff",
    "--sb-color-primary-contrast" => "#10122e",
    "--sb-color-accent" => "#ff9a52",
    "--sb-color-success" => "#4ade80",
    "--sb-color-warning" => "#fbbf24",
    "--sb-color-danger" => "#ff7a7f",
    "--sb-chart-1" => "#8790ff",
    "--sb-chart-2" => "#ff9a52",
    "--sb-chart-3" => "#2dd4bf",
    "--sb-chart-4" => "#fbbf24",
    "--sb-chart-5" => "#f472b6"
  }

  @shared %{
    "--sb-font-sans" =>
      ~s("Figtree", ui-sans-serif, system-ui, -apple-system, "Segoe UI", Roboto, "Helvetica Neue", Arial, sans-serif),
    "--sb-font-display" =>
      ~s("Bricolage Grotesque", "Figtree", ui-sans-serif, system-ui, -apple-system, "Segoe UI", sans-serif),
    "--sb-font-serif" => ~s(ui-serif, Georgia, Cambria, "Times New Roman", serif),
    "--sb-font-mono" =>
      ~s("JetBrains Mono", ui-monospace, SFMono-Regular, Menlo, Consolas, monospace),
    "--sb-radius" => "14px",
    "--sb-radius-small" => "8px",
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

  @sets [:shared, :light, :dark]
  @color ~r/\A#[0-9a-fA-F]{6}\z/
  @value ~r/\A[\w\s,."'%()#+-]{1,200}\z/u

  @doc """
  The default tokens, as `get_theme/1` returns them.
  """
  def defaults, do: %{shared: @shared, light: @light, dark: @dark}

  @doc """
  The workspace's tokens: `shared` (fonts, radii, spacing) plus `light` and
  `dark` color sets, with the workspace's overrides applied.
  """
  def get_theme(%Scope{} = scope) do
    with :ok <- Policy.authorize(scope, :read) do
      {:ok, merge(defaults(), get_overrides(scope))}
    end
  end

  defp get_overrides(scope) do
    case Repo.get_by(Theme, org_id: Scope.org_id(scope)) do
      nil -> %{shared: %{}, light: %{}, dark: %{}}
      theme -> Map.take(theme, @sets)
    end
  end

  defp merge(base, overrides),
    do: Map.new(@sets, &{&1, Map.merge(base[&1], Map.get(overrides, &1, %{}))})

  @doc """
  Checks a full or partial set of tokens (`%{"light" => %{"--sb-…" => v}}`,
  string or atom set keys) without saving. Returns `{:ok, tokens}` with
  every set present, or `{:error, errors}` listing `{set, name, message}`.
  """
  def validate(tokens) when is_map(tokens) do
    {sets, errors} =
      Enum.map_reduce(@sets, [], fn set, errors ->
        given = Map.get(tokens, set) || Map.get(tokens, Atom.to_string(set)) || %{}
        allowed = defaults()[set]

        {valid, bad} =
          Enum.split_with(given, fn {name, value} -> valid_token?(set, allowed, name, value) end)

        errors =
          errors ++
            Enum.map(bad, fn {name, value} -> {set, name, error(allowed, name, value)} end)

        {{set, Map.new(valid, fn {name, value} -> {name, String.trim(value)} end)}, errors}
      end)

    if errors == [], do: {:ok, Map.new(sets)}, else: {:error, errors}
  end

  defp valid_token?(set, allowed, name, value) do
    is_binary(value) and Map.has_key?(allowed, name) and
      Regex.match?(if(color_set?(set, name), do: @color, else: @value), String.trim(value))
  end

  defp color_set?(set, name),
    do: set in [:light, :dark] or String.starts_with?(name, "--sb-color")

  defp error(allowed, name, _value) when not is_map_key(allowed, name), do: "isn't a theme token"
  defp error(_allowed, "--sb-" <> _, _value), do: "isn't a valid value"

  @doc """
  Saves the workspace's theme. Only values that differ from the defaults
  are stored, so later changes to defaults still reach the workspace. Needs
  `:manage_org`.
  """
  def update_theme(%Scope{} = scope, tokens) do
    with :ok <- Policy.authorize(scope, :manage_org),
         {:ok, tokens} <- validate(tokens) do
      overrides =
        Map.new(@sets, fn set ->
          {set, Map.reject(tokens[set], fn {name, value} -> defaults()[set][name] == value end)}
        end)

      now = DateTime.utc_now(:second)

      Repo.insert(
        struct(Theme, Map.merge(overrides, %{org_id: Scope.org_id(scope)})),
        on_conflict: [set: Map.to_list(overrides) ++ [updated_at: now]],
        conflict_target: :org_id
      )
      |> case do
        {:ok, _theme} -> get_theme(scope)
        error -> error
      end
    end
  end

  @doc """
  Puts every token back to its default.
  """
  def reset_theme(%Scope{} = scope) do
    with :ok <- Policy.authorize(scope, :manage_org) do
      Repo.delete_all(from t in Theme, where: t.org_id == ^Scope.org_id(scope))
      get_theme(scope)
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
