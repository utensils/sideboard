defmodule SideboardMCP.Tools.CreateFolder do
  @moduledoc """
  Creates a folder, at the top level or inside `parent_id`. Names are unique
  within their parent (ignoring case). Call list_folders first to reuse an
  existing folder rather than creating a near-duplicate.
  """
  use Anubis.Server.Component,
    type: :tool,
    annotations: %{"readOnlyHint" => false, "destructiveHint" => false, "openWorldHint" => false}

  alias Sideboard.Library
  alias SideboardMCP.{Present, Reply}

  schema do
    field :name, :string, required: true, description: "Folder name, without slashes"

    field :parent_id, :integer,
      description: "Id of the folder to create it in; omit for top level"
  end

  @doc "The `Sideboard.Policy` action this tool needs."
  def required_action, do: :write

  @impl true
  def execute(params, frame) do
    Reply.authorized(frame, required_action(), fn scope ->
      case Library.create_folder(scope, params) do
        {:ok, folder} -> Reply.ok(frame, %{folder: Present.folder(folder)})
        {:error, reason} -> Reply.error(frame, reason, "folder")
      end
    end)
  end
end
