defmodule SideboardWeb.TokenLive.Index do
  use SideboardWeb, :live_view

  import SideboardWeb.ArtifactComponents, only: [time_ago: 1]
  import SideboardWeb.McpSetupComponents, only: [mcp_setup: 1]

  alias Sideboard.{Agents, Policy}
  alias SideboardWeb.McpSetupComponents

  @expiry_options [{"Never", ""}, {"30 days", "30"}, {"90 days", "90"}, {"1 year", "365"}]

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app
      flash={@flash}
      current_scope={@current_scope}
      user_orgs={@user_orgs}
      active={:tokens}
    >
      <.header>
        API tokens
        <:subtitle>
          Personal tokens let agents and scripts use Sideboard's MCP server as you, in {@current_scope.org.name} only. A token can never do more than your role ({@current_scope.role}) allows.
        </:subtitle>
      </.header>

      <div
        :if={@new_token}
        id="new-token"
        class="rounded-box border border-success/40 bg-success/10 p-5 space-y-3"
      >
        <p class="font-semibold flex items-center gap-2">
          <.icon name="hero-check-circle" class="size-5 text-success" />
          Copy your new token now. You won't be able to see it again.
        </p>
        <.copy_command id="new-token-value" command={@new_token} />
        <p class="text-sm font-semibold">Connect an agent:</p>
        <.mcp_setup
          id="new-token-connect"
          mcp_url={@mcp_url}
          token={@new_token}
          client={@mcp_client}
        />
      </div>

      <.form
        for={@form}
        id="token-form"
        phx-change="validate"
        phx-submit="create"
        class="sb-card"
      >
        <div class="p-6 space-y-2">
          <h2 class="font-display text-lg font-semibold">New token</h2>
          <.input
            field={@form[:name]}
            label="Name"
            placeholder="e.g. Claude, Codex, Antigravity, CI script"
          />
          <fieldset class="fieldset">
            <legend class="label">Scopes</legend>
            <label :for={scope <- @scopes} class="label gap-2">
              <input
                type="checkbox"
                name={@form[:scopes].name <> "[]"}
                value={scope}
                checked={scope in (@form[:scopes].value || [])}
                class="checkbox checkbox-sm checkbox-success"
              />
              <span class="font-mono text-sm">{scope}</span>
            </label>
            <p :for={msg <- scope_errors(@form)} class="text-error text-sm">{msg}</p>
          </fieldset>
          <.input
            id="api_token_expires_in"
            name="api_token[expires_in]"
            value={@expires_in}
            type="select"
            label="Expires"
            options={@expiry_options}
          />
          <div class="flex justify-end">
            <.button class="btn btn-primary" phx-disable-with="Creating...">Create token</.button>
          </div>
        </div>
      </.form>

      <div class="sb-card">
        <div class="p-6 space-y-2">
          <h2 class="font-display text-lg font-semibold">Your tokens</h2>
          <p :if={@tokens == []} class="text-base-content/70 text-sm" id="no-tokens">
            You have no tokens in this workspace.
          </p>
          <ul :if={@tokens != []} class="divide-y divide-base-300" id="tokens">
            <li :for={token <- @tokens} id={"token-#{token.id}"} class="py-3 flex items-center gap-4">
              <span class="grid place-items-center size-9 rounded-[10px] bg-base-200 shrink-0">
                <.icon name="hero-key" class="size-4 text-base-content/70" />
              </span>
              <div class="flex-1 min-w-0">
                <p class="font-semibold truncate">{token.name}</p>
                <p class="text-xs text-base-content/60">
                  <span class="font-mono">{token.token_prefix}…</span>
                  · {Enum.join(token.scopes, ", ")} · {if token.last_used_at,
                    do: "used #{time_ago(token.last_used_at)}",
                    else: "never used"}
                  <span :if={token.expires_at}>
                    · expires {Calendar.strftime(token.expires_at, "%b %-d, %Y")}
                  </span>
                </p>
              </div>
              <button
                class="btn btn-sm btn-ghost text-error"
                phx-click="revoke"
                phx-value-id={token.id}
                data-confirm={"Revoke #{token.name}? Agents using it will lose access immediately."}
              >
                Revoke
              </button>
            </li>
          </ul>
        </div>
      </div>
    </Layouts.app>
    """
  end

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(
       page_title: "API tokens",
       scopes: Policy.oauth_scopes(),
       expiry_options: @expiry_options,
       mcp_url: SideboardMCP.resource_url(),
       mcp_client: :claude,
       new_token: nil,
       expires_in: ""
     )
     |> assign_form(Agents.change_api_token(%{scopes: Policy.oauth_scopes()}))
     |> assign_tokens()}
  end

  @impl true
  def handle_event("select_mcp_client", %{"client" => client}, socket) do
    {:noreply, assign(socket, :mcp_client, McpSetupComponents.parse_client(client))}
  end

  def handle_event("validate", %{"api_token" => params}, socket) do
    changeset =
      params |> token_attrs() |> Agents.change_api_token() |> Map.put(:action, :validate)

    {:noreply, socket |> assign_form(changeset) |> assign(:expires_in, params["expires_in"])}
  end

  def handle_event("create", %{"api_token" => params}, socket) do
    case Agents.create_api_token(socket.assigns.current_scope, token_attrs(params)) do
      {:ok, raw, _token} ->
        {:noreply,
         socket
         |> assign(new_token: raw, expires_in: "")
         |> assign_form(Agents.change_api_token(%{scopes: Policy.oauth_scopes()}))
         |> assign_tokens()}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, socket |> assign_form(changeset) |> assign(:expires_in, params["expires_in"])}
    end
  end

  def handle_event("revoke", %{"id" => id}, socket) do
    case Agents.revoke_api_token(socket.assigns.current_scope, id) do
      {:ok, token} ->
        {:noreply, socket |> put_flash(:info, "Revoked #{token.name}.") |> assign_tokens()}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "That token doesn't exist.")}
    end
  end

  defp token_attrs(params) do
    %{
      name: params["name"],
      scopes: params["scopes"] || [],
      expires_at: expires_at(params["expires_in"])
    }
  end

  defp expires_at(days) when days in ["30", "90", "365"] do
    DateTime.utc_now(:second) |> DateTime.add(String.to_integer(days), :day)
  end

  defp expires_at(_days), do: nil

  defp assign_form(socket, changeset) do
    assign(socket, :form, to_form(changeset, as: "api_token"))
  end

  defp assign_tokens(socket) do
    assign(socket, :tokens, Agents.list_api_tokens(socket.assigns.current_scope))
  end

  defp scope_errors(form) do
    if Phoenix.Component.used_input?(form[:scopes]) or form.source.action,
      do: Enum.map(form[:scopes].errors, &translate_error/1),
      else: []
  end
end
