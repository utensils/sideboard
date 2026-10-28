defmodule SideboardMCP.Tools.ListComments do
  @moduledoc """
  Lists an artifact's comment threads, oldest first, with replies. Each
  thread has a status (`open` or `resolved`), its author (person or agent)
  and, when anchored, the CSS selector and quoted text it refers to plus the
  version it was written on. Check open threads before editing: they often
  say what needs to change.
  """
  use Anubis.Server.Component,
    type: :tool,
    annotations: %{"readOnlyHint" => true, "openWorldHint" => false}

  alias Sideboard.{AgentPresence, Discussions, Library}
  alias SideboardMCP.{Present, Reply}

  schema do
    field :artifact_id, :integer, required: true, description: "The artifact's id"

    field :status, :enum,
      values: ["open", "resolved", "all"],
      description: "Which threads to return (default open)"
  end

  @doc "The `Sideboard.Policy` action this tool needs."
  def required_action, do: :read

  @impl true
  def execute(params, frame) do
    Reply.authorized(frame, required_action(), fn scope ->
      status =
        case params[:status] || "open" do
          "all" -> nil
          status -> String.to_existing_atom(status)
        end

      case Library.get_artifact(scope, params.artifact_id) do
        {:ok, artifact} ->
          AgentPresence.touch(scope, artifact.id, :reading)

          threads = Discussions.list_comments(scope, artifact.id, status: status)

          Reply.ok(frame, %{
            count: length(threads),
            threads: Enum.map(threads, &Present.comment/1)
          })

        {:error, reason} ->
          Reply.error(frame, reason, "artifact")
      end
    end)
  end
end
