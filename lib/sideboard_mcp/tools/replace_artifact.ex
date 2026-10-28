defmodule SideboardMCP.Tools.ReplaceArtifact do
  @moduledoc """
  Replaces an artifact's whole HTML with a new document, saved as a new
  version on top of `base_version`. Prefer edit_artifact for revisions; use
  this only for rewrites where most of the document changes. You must still
  pass the version you read; a stale base returns `version_conflict`.
  """
  use Anubis.Server.Component,
    type: :tool,
    annotations: %{"readOnlyHint" => false, "destructiveHint" => true, "openWorldHint" => false}

  alias Sideboard.Library
  alias SideboardMCP.Reply

  schema do
    field :artifact_id, :integer, required: true, description: "The artifact's id"

    field :base_version, :integer,
      required: true,
      description: "The version you read (get_artifact's `version`)"

    field :html, :string, required: true, description: "The complete new HTML document"
    field :change_summary, :string, description: "What you changed and why, in a sentence"
  end

  @doc "The `Sideboard.Policy` action this tool needs."
  def required_action, do: :write

  @impl true
  def execute(params, frame) do
    Reply.authorized(frame, required_action(), fn scope ->
      result =
        Library.create_version(scope, params.artifact_id, params.base_version, %{
          html: params.html,
          change_summary: params[:change_summary],
          source: :mcp
        })

      Reply.write_result(frame, result, params.artifact_id)
    end)
  end
end
