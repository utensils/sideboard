defmodule SideboardMCP.Tools.ListVersions do
  @moduledoc """
  Lists an artifact's version history, newest first: number, author (person
  or agent), change summary and time. Read a specific version with
  get_artifact's `version`. restore_version copies its HTML into a new version
  and keeps the current title, description, folder and tags.
  """
  use Anubis.Server.Component,
    type: :tool,
    annotations: %{"readOnlyHint" => true, "openWorldHint" => false}

  alias Sideboard.{AgentPresence, Library}
  alias SideboardMCP.{Present, Reply}

  schema do
    field :artifact_id, :integer, required: true, description: "The artifact's id"
    field :limit, :integer, description: "Maximum versions to return (default 20)"
  end

  @doc "The `Sideboard.Policy` action this tool needs."
  def required_action, do: :read

  @impl true
  def execute(params, frame) do
    Reply.authorized(frame, required_action(), fn scope ->
      case Library.get_artifact(scope, params.artifact_id) do
        {:ok, artifact} ->
          AgentPresence.touch(scope, artifact.id, :reading)

          versions =
            scope
            |> Library.list_versions(artifact.id)
            |> Enum.take(params[:limit] || 20)
            |> Enum.map(&Present.version/1)

          Reply.ok(frame, %{current_version: artifact.current_version_number, versions: versions})

        {:error, reason} ->
          Reply.error(frame, reason, "artifact")
      end
    end)
  end
end
