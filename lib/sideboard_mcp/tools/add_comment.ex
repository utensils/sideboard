defmodule SideboardMCP.Tools.AddComment do
  @moduledoc """
  Starts a comment thread on an artifact, for feedback, questions or notes
  for the people and agents working on it. To point at a specific spot, pass
  `anchor_selector` (a CSS selector for the element, e.g. "#revenue" or
  "section:nth-of-type(2) h2") and `anchor_quote` (a short exact quote of the
  text, up to ~120 characters) so the comment can be re-found after edits.
  To answer an existing thread use reply_to_comment instead.
  """
  use Anubis.Server.Component,
    type: :tool,
    annotations: %{"readOnlyHint" => false, "destructiveHint" => false, "openWorldHint" => false}

  alias Sideboard.{AgentPresence, Discussions}
  alias SideboardMCP.{Present, Reply}

  schema do
    field :artifact_id, :integer, required: true, description: "The artifact's id"
    field :body, :string, required: true, description: "The comment, plain text"
    field :anchor_selector, :string, description: "CSS selector of the element it refers to"
    field :anchor_quote, :string, description: "Short exact quote of the text it refers to"
  end

  @doc "The `Sideboard.Policy` action this tool needs."
  def required_action, do: :comment

  @impl true
  def execute(params, frame) do
    Reply.authorized(frame, required_action(), fn scope ->
      case Discussions.add_comment(scope, params.artifact_id, params) do
        {:ok, comment} ->
          AgentPresence.touch(scope, comment.artifact_id, :commenting)
          Reply.ok(frame, %{comment: Present.comment(comment)})

        {:error, reason} ->
          Reply.error(frame, reason, "artifact")
      end
    end)
  end
end
