defmodule SideboardMCP.Tools.ListFolders do
  @moduledoc """
  Lists every folder in this workspace with its id, parent and full path
  (e.g. "Reports/Q3"). Use the ids with search_artifacts, create_artifact,
  update_artifact_metadata and create_folder.
  """
  use Anubis.Server.Component,
    type: :tool,
    annotations: %{"readOnlyHint" => true, "openWorldHint" => false}

  alias Sideboard.Library
  alias SideboardMCP.{Present, Reply}

  schema do
  end

  @doc "The `Sideboard.Policy` action this tool needs."
  def required_action, do: :read

  @impl true
  def execute(_params, frame) do
    Reply.authorized(frame, required_action(), fn scope ->
      folders = Library.list_folders(scope)
      paths = Present.folder_paths(folders)

      folders =
        folders
        |> Enum.map(&Present.folder(&1, paths))
        |> Enum.sort_by(& &1.path)

      Reply.ok(frame, %{folders: folders})
    end)
  end
end
