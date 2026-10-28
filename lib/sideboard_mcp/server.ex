defmodule SideboardMCP.Server do
  @moduledoc """
  The Sideboard MCP server, mounted at `/mcp` over Streamable HTTP. It serves
  both the stateless 2026-07-28 protocol and the earlier session-based ones.

  Authentication happens before requests reach it (see `SideboardMCP`), and
  every tool authorizes through `SideboardMCP.Reply.authorized/3`.
  """
  use Anubis.Server,
    name: "sideboard",
    version: "0.1.0",
    capabilities: [:tools, :resources, :prompts]

  component SideboardMCP.Tools.Whoami, name: "whoami"
  component SideboardMCP.Tools.SearchArtifacts, name: "search_artifacts"
  component SideboardMCP.Tools.ListFolders, name: "list_folders"
  component SideboardMCP.Tools.CreateFolder, name: "create_folder"
  component SideboardMCP.Tools.GetArtifact, name: "get_artifact"
  component SideboardMCP.Tools.CreateArtifact, name: "create_artifact"
  component SideboardMCP.Tools.EditArtifact, name: "edit_artifact"
  component SideboardMCP.Tools.ReplaceArtifact, name: "replace_artifact"
  component SideboardMCP.Tools.UpdateArtifactMetadata, name: "update_artifact_metadata"
  component SideboardMCP.Tools.ListVersions, name: "list_versions"
  component SideboardMCP.Tools.RestoreVersion, name: "restore_version"
  component SideboardMCP.Tools.ListComments, name: "list_comments"
  component SideboardMCP.Tools.AddComment, name: "add_comment"
  component SideboardMCP.Tools.ReplyToComment, name: "reply_to_comment"
  component SideboardMCP.Tools.ResolveComment, name: "resolve_comment"
  component SideboardMCP.Tools.GetDesignGuide, name: "get_design_guide"
  component SideboardMCP.Tools.GetTheme, name: "get_theme"
  component SideboardMCP.Resources.DesignGuide
  component SideboardMCP.Prompts.DesignGuide, name: "design_guide"

  @impl true
  def init(client_info, frame), do: {:ok, assign(frame, :client_info, client_info)}
end
