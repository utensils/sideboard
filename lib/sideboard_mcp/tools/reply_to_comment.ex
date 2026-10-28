defmodule SideboardMCP.Tools.ReplyToComment do
  @moduledoc """
  Replies to a comment thread (replying to a reply adds to the same thread).
  Use it to answer a question, say what you changed in response, or explain
  why you didn't. If your reply settles the thread, also call
  resolve_comment.
  """
  use Anubis.Server.Component,
    type: :tool,
    annotations: %{"readOnlyHint" => false, "destructiveHint" => false, "openWorldHint" => false}

  alias Sideboard.{AgentPresence, Discussions}
  alias SideboardMCP.{Present, Reply}

  schema do
    field :comment_id, :integer, required: true, description: "The comment to reply to"
    field :body, :string, required: true, description: "The reply, plain text"
  end

  @doc "The `Sideboard.Policy` action this tool needs."
  def required_action, do: :comment

  @impl true
  def execute(params, frame) do
    Reply.authorized(frame, required_action(), fn scope ->
      case Discussions.reply_to_comment(scope, params.comment_id, %{body: params.body}) do
        {:ok, reply} ->
          AgentPresence.touch(scope, reply.artifact_id, :commenting)
          Reply.ok(frame, %{reply: Present.comment(reply)})

        {:error, reason} ->
          Reply.error(frame, reason, "comment")
      end
    end)
  end
end
