defmodule SideboardMCP.Tools.GetArtifact do
  @moduledoc """
  Reads an artifact: its HTML, metadata, current version number, app URL and
  how many comment threads are open. Pass `version` to read an older version.

  Always read the artifact right before changing it. The `version` field in
  the result is what you pass as `base_version` to edit_artifact,
  replace_artifact, update_artifact_metadata or restore_version. Check open
  comments (list_comments) before editing, since they may ask for changes.
  For metadata writes also pass `metadata_revision` as `base_metadata_revision`.
  """
  use Anubis.Server.Component,
    type: :tool,
    annotations: %{"readOnlyHint" => true, "openWorldHint" => false}

  alias Sideboard.{AgentPresence, Discussions, Library}
  alias SideboardMCP.{Present, Reply}

  schema do
    field :artifact_id, :integer, description: "The artifact's id"
    field :slug, :string, description: "The artifact's slug (from its URL), instead of the id"
    field :version, :integer, description: "An older version number to read; omit for the current"
  end

  @doc "The `Sideboard.Policy` action this tool needs."
  def required_action, do: :read

  @impl true
  def execute(params, frame) do
    Reply.authorized(frame, required_action(), fn scope ->
      with {:ok, artifact} <- fetch(scope, params),
           {:ok, version} <- Library.get_version(scope, artifact.id, params[:version] || :current) do
        open = scope |> Discussions.list_comments(artifact.id, status: :open) |> length()
        AgentPresence.touch(scope, artifact.id, :reading)

        Reply.ok(
          frame,
          Present.artifact(artifact, scope)
          |> Map.merge(%{
            showing_version: Present.version(version),
            open_comment_threads: open,
            html: version.html
          })
        )
      else
        {:error, reason} -> Reply.error(frame, reason, "artifact or version")
      end
    end)
  end

  defp fetch(scope, %{artifact_id: id}) when is_integer(id), do: Library.get_artifact(scope, id)

  defp fetch(scope, %{slug: slug}) when is_binary(slug),
    do: Library.get_artifact_by_slug(scope, slug)

  defp fetch(_scope, _params), do: {:error, :not_found}
end
