defmodule SideboardMCP.Tools.Whoami do
  @moduledoc """
  Shows who you are acting as: the user, the workspace (org), your role, your
  agent identity, the scopes this token was granted and what you are allowed
  to do. Call it first if you are unsure which workspace you are in or why a
  tool returned `forbidden` or `insufficient_scope`.
  """
  use Anubis.Server.Component,
    type: :tool,
    annotations: %{"readOnlyHint" => true, "openWorldHint" => false}

  alias Sideboard.{Agents, Orgs, Policy}
  alias SideboardMCP.Reply

  schema do
  end

  @doc "Any valid token may call this tool."
  def required_action, do: nil

  @impl true
  def execute(_params, frame) do
    scope = Reply.scope(frame)

    Reply.ok(frame, %{
      user: %{id: scope.user.id, name: Orgs.display_name(scope.user), email: scope.user.email},
      org: %{id: scope.org.id, name: scope.org.name, slug: scope.org.slug},
      role: scope.role,
      agent: %{id: scope.agent.id, name: Agents.label(scope.agent)},
      granted_scopes: scope.grants,
      can: %{
        read: Policy.can?(scope, :read),
        write: Policy.can?(scope, :write),
        comment: Policy.can?(scope, :comment)
      },
      client_info: frame.assigns[:client_info]
    })
  end
end
