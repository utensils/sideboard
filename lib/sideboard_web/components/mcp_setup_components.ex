defmodule SideboardWeb.McpSetupComponents do
  @moduledoc """
  Shared MCP client setup instructions for Claude Code, Codex and Antigravity,
  supporting both OAuth sign-in and personal API tokens.
  """
  use SideboardWeb, :html

  @clients [
    {:claude, "Claude Code"},
    {:codex, "Codex"},
    {:antigravity, "Antigravity"}
  ]

  @doc """
  Converts a client parameter string from a LiveView event into a known client atom.
  """
  def parse_client("codex"), do: :codex
  def parse_client("antigravity"), do: :antigravity
  def parse_client(_), do: :claude

  @doc """
  Renders tabbed MCP connection instructions for Claude Code, Codex and Antigravity.

  When `token` is `nil`, shows OAuth setup instructions. When `token` is a personal
  API token string, shows bearer-token setup instructions.
  """
  attr :id, :string, required: true
  attr :mcp_url, :string, required: true
  attr :token, :string, default: nil
  attr :client, :atom, default: :claude, values: [:claude, :codex, :antigravity]
  attr :on_select, :string, default: "select_mcp_client"

  def mcp_setup(assigns) do
    assigns = assign(assigns, :clients, @clients)

    ~H"""
    <div id={@id} class="space-y-3">
      <div class="sb-segmented" role="tablist" aria-label="Agent client">
        <button
          :for={{key, label} <- @clients}
          id={"#{@id}-tab-#{key}"}
          type="button"
          role="tab"
          aria-selected={to_string(@client == key)}
          class={@client == key && "sb-on"}
          phx-click={@on_select}
          phx-value-client={key}
        >
          {label}
        </button>
      </div>

      <.client_instructions id={@id} client={@client} mcp_url={@mcp_url} token={@token} />
    </div>
    """
  end

  attr :id, :string, required: true
  attr :client, :atom, required: true
  attr :mcp_url, :string, required: true
  attr :token, :string, default: nil

  defp client_instructions(%{client: :claude, token: nil} = assigns) do
    ~H"""
    <div id={"#{@id}-panel"} role="tabpanel" class="space-y-2">
      <.copy_command
        id={"#{@id}-command"}
        command={"claude mcp add --transport http sideboard #{@mcp_url}"}
      />
      <p class="text-sm text-base-content/65">
        Then run <code class="font-mono text-base-content">/mcp</code>
        in Claude Code and choose to authenticate.
      </p>
    </div>
    """
  end

  defp client_instructions(%{client: :claude} = assigns) do
    ~H"""
    <div id={"#{@id}-panel"} role="tabpanel" class="space-y-2">
      <.copy_command
        id={"#{@id}-command"}
        command={"claude mcp add --transport http sideboard #{@mcp_url} --header \"Authorization: Bearer #{@token}\""}
      />
    </div>
    """
  end

  defp client_instructions(%{client: :codex, token: nil} = assigns) do
    ~H"""
    <div id={"#{@id}-panel"} role="tabpanel" class="space-y-2">
      <.copy_command
        id={"#{@id}-command"}
        command={"codex mcp add sideboard --url #{@mcp_url}"}
      />
      <p class="text-sm text-base-content/65">
        Then run <code class="font-mono text-base-content">codex mcp login sideboard</code>
        (or <code class="font-mono text-base-content">/mcp</code>
        in Codex) to sign in.
      </p>
    </div>
    """
  end

  defp client_instructions(%{client: :codex} = assigns) do
    command =
      """
      export SIDEBOARD_TOKEN="#{assigns.token}"
      codex mcp add sideboard --url #{assigns.mcp_url} --bearer-token-env-var SIDEBOARD_TOKEN
      """
      |> String.trim_trailing()

    assigns = assign(assigns, :command, command)

    ~H"""
    <div id={"#{@id}-panel"} role="tabpanel" class="space-y-2">
      <.copy_command id={"#{@id}-command"} command={@command} multiline />
      <p class="text-sm text-base-content/65">
        Codex reads the token from <code class="font-mono text-base-content">SIDEBOARD_TOKEN</code>
        — add the export to your shell profile so it persists across sessions.
      </p>
    </div>
    """
  end

  defp client_instructions(%{client: :antigravity, token: nil} = assigns) do
    assigns = assign(assigns, :config_json, antigravity_config(assigns.mcp_url, nil))

    ~H"""
    <div id={"#{@id}-panel"} role="tabpanel" class="space-y-2">
      <.copy_command
        id={"#{@id}-command"}
        command={"agy mcp add sideboard #{@mcp_url}"}
      />
      <p class="text-sm text-base-content/65">
        Then authenticate in Antigravity CLI with <code class="font-mono text-base-content">/mcp</code>,
        or in Antigravity App / IDE under <strong>Customizations → MCP Servers</strong>.
      </p>
      <details class="text-sm text-base-content/65">
        <summary class="cursor-pointer hover:text-base-content">
          Or edit <code class="font-mono text-base-content">~/.gemini/config/mcp_config.json</code>
        </summary>
        <div class="mt-2">
          <.copy_command id={"#{@id}-config"} command={@config_json} multiline />
        </div>
      </details>
    </div>
    """
  end

  defp client_instructions(%{client: :antigravity} = assigns) do
    assigns = assign(assigns, :config_json, antigravity_config(assigns.mcp_url, assigns.token))

    ~H"""
    <div id={"#{@id}-panel"} role="tabpanel" class="space-y-2">
      <.copy_command
        id={"#{@id}-command"}
        command={"agy mcp add --header \"Authorization: Bearer #{@token}\" sideboard #{@mcp_url}"}
      />
      <details class="text-sm text-base-content/65">
        <summary class="cursor-pointer hover:text-base-content">
          Or edit <code class="font-mono text-base-content">~/.gemini/config/mcp_config.json</code>
        </summary>
        <div class="mt-2">
          <.copy_command id={"#{@id}-config"} command={@config_json} multiline />
        </div>
      </details>
    </div>
    """
  end

  defp antigravity_config(mcp_url, nil) do
    """
    {
      "mcpServers": {
        "sideboard": {
          "serverUrl": #{Jason.encode!(mcp_url)}
        }
      }
    }
    """
    |> String.trim_trailing()
  end

  defp antigravity_config(mcp_url, token) do
    """
    {
      "mcpServers": {
        "sideboard": {
          "serverUrl": #{Jason.encode!(mcp_url)},
          "headers": {
            "Authorization": #{Jason.encode!("Bearer #{token}")}
          }
        }
      }
    }
    """
    |> String.trim_trailing()
  end
end
