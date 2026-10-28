defmodule SideboardMCP.Tools.UpdateArtifactMetadata do
  @moduledoc """
  Changes an artifact's title, description, folder or tags without touching
  its HTML (no new version is created). Only the fields you pass change;
  `tags` replaces the whole tag list. Pass `folder_id: 0` to move it to the
  top level. Requires the current `base_version`, like content edits.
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

    field :title, :string, description: "New title"
    field :description, :string, description: "New description"
    field :folder_id, :integer, description: "Folder to move it to; 0 for the top level"
    field :tags, {:list, :string}, description: "The complete new list of tag names"
  end

  @doc "The `Sideboard.Policy` action this tool needs."
  def required_action, do: :write

  @impl true
  def execute(params, frame) do
    Reply.authorized(frame, required_action(), fn scope ->
      attrs =
        params
        |> Map.take([:title, :description, :folder_id, :tags])
        |> Map.reject(fn {_key, value} -> is_nil(value) end)
        |> move_to_top_level()

      result = Library.update_artifact(scope, params.artifact_id, params.base_version, attrs)
      Reply.write_result(frame, result, params.artifact_id)
    end)
  end

  defp move_to_top_level(%{folder_id: 0} = attrs), do: %{attrs | folder_id: nil}
  defp move_to_top_level(attrs), do: attrs
end
