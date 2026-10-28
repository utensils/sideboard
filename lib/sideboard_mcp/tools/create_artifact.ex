defmodule SideboardMCP.Tools.CreateArtifact do
  @moduledoc """
  Publishes a new artifact: one self-contained HTML document (inline CSS and
  JS; external scripts only from the workspace's CDN allowlist). Read the
  design guide (get_design_guide) first and use the workspace theme
  (get_theme). Search first so you don't duplicate an existing artifact;
  to revise one, use edit_artifact instead. Returns the artifact at version 1.
  """
  use Anubis.Server.Component,
    type: :tool,
    annotations: %{"readOnlyHint" => false, "destructiveHint" => false, "openWorldHint" => false}

  alias Sideboard.Library
  alias SideboardMCP.Reply

  schema do
    field :title, :string, required: true, description: "Short human title"
    field :html, :string, required: true, description: "The complete HTML document"

    field :description, :string,
      description: "One or two sentences on what it is and who it's for"

    field :folder_id, :integer, description: "Folder to put it in (see list_folders)"
    field :tags, {:list, :string}, description: "Tag names; new ones are created"
    field :change_summary, :string, description: "What this first version contains"
  end

  @doc "The `Sideboard.Policy` action this tool needs."
  def required_action, do: :write

  @impl true
  def execute(params, frame) do
    Reply.authorized(frame, required_action(), fn scope ->
      result = Library.create_artifact(scope, Map.put(params, :source, :mcp))
      Reply.write_result(frame, result, nil)
    end)
  end
end
