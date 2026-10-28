defmodule SideboardMCP.Tools.ResolveComment do
  @moduledoc """
  Marks a comment thread resolved, recording you (the agent and the person
  you act for) as the resolver. Resolve only when the feedback has been
  addressed (for example after the edit it asked for) or answered; add a
  short reply first saying what you did.
  """
  use Anubis.Server.Component,
    type: :tool,
    annotations: %{"readOnlyHint" => false, "destructiveHint" => false, "openWorldHint" => false}

  alias Sideboard.{AgentPresence, Discussions}
  alias SideboardMCP.{Present, Reply}

  schema do
    field :comment_id, :integer, required: true, description: "The thread (or any reply in it)"
  end

  @doc "The `Sideboard.Policy` action this tool needs."
  def required_action, do: :comment

  @impl true
  def execute(params, frame) do
    Reply.authorized(frame, required_action(), fn scope ->
      case Discussions.resolve_comment(scope, params.comment_id) do
        {:ok, thread} ->
          AgentPresence.touch(scope, thread.artifact_id, :commenting)
          Reply.ok(frame, %{thread: Present.comment(thread)})

        {:error, reason} ->
          Reply.error(frame, reason, "comment")
      end
    end)
  end
end
