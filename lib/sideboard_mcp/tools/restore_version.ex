defmodule SideboardMCP.Tools.RestoreVersion do
  @moduledoc """
  Rolls an artifact back to an earlier version by saving a copy of it as a
  new version (history is never rewritten). Pass the current version as
  `base_version`. Use list_versions to pick the version to restore.
  """
  use Anubis.Server.Component,
    type: :tool,
    annotations: %{"readOnlyHint" => false, "destructiveHint" => false, "openWorldHint" => false}

  alias Sideboard.Library
  alias SideboardMCP.Reply

  schema do
    field :artifact_id, :integer, required: true, description: "The artifact's id"
    field :version, :integer, required: true, description: "The version number to restore"

    field :base_version, :integer,
      required: true,
      description: "The artifact's current version (get_artifact's `version`)"

    field :change_summary, :string, description: "Why you are restoring it"
  end

  @doc "The `Sideboard.Policy` action this tool needs."
  def required_action, do: :write

  @impl true
  def execute(params, frame) do
    Reply.authorized(frame, required_action(), fn scope ->
      attrs = if params[:change_summary], do: %{change_summary: params.change_summary}, else: %{}

      result =
        Library.restore_version(
          scope,
          params.artifact_id,
          params.version,
          params.base_version,
          attrs
        )

      Reply.write_result(frame, result, params.artifact_id)
    end)
  end
end
