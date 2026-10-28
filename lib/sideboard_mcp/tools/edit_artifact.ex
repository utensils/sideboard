defmodule SideboardMCP.Tools.EditArtifact do
  @moduledoc """
  The preferred way to revise an artifact: targeted find-and-replace edits on
  its HTML, saved as a new version on top of `base_version`.

  Each edit's `old_string` must appear exactly once in the document (after the
  previous edits are applied), so include enough surrounding text to make it
  unique and copy it exactly from get_artifact's html. Use an empty
  `new_string` to delete. Edits are all-or-nothing.

  If someone else saved since your `base_version`, you get a
  `version_conflict` with what changed; re-read with get_artifact and retry.
  Keep other people's content intact and write a meaningful change_summary.
  """
  use Anubis.Server.Component,
    type: :tool,
    annotations: %{"readOnlyHint" => false, "destructiveHint" => false, "openWorldHint" => false}

  alias Sideboard.Library
  alias SideboardMCP.Reply

  schema do
    field :artifact_id, :integer, required: true, description: "The artifact's id"

    field :base_version, :integer,
      required: true,
      description: "The version you read (get_artifact's `version`)"

    embeds_many :edits, required: true, description: "Replacements, applied in order" do
      field :old_string, :string, required: true, description: "Exact text to find, once"
      field :new_string, :string, required: true, description: "Replacement text; empty deletes"
    end

    field :change_summary, :string, description: "What you changed and why, in a sentence"
  end

  @doc "The `Sideboard.Policy` action this tool needs."
  def required_action, do: :write

  @impl true
  def execute(params, frame) do
    Reply.authorized(frame, required_action(), fn scope ->
      result =
        Library.edit_artifact(scope, params.artifact_id, params.base_version, params.edits, %{
          change_summary: params[:change_summary],
          source: :mcp
        })

      Reply.write_result(frame, result, params.artifact_id)
    end)
  end
end
