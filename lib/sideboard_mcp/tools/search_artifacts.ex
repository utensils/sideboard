defmodule SideboardMCP.Tools.SearchArtifacts do
  @moduledoc """
  Finds artifacts in this workspace by words in their title, description or
  visible text, optionally within a folder and/or carrying all given tags.
  With no query it lists the most recently updated artifacts. Use it before
  creating something new, to check whether an artifact for the topic already
  exists and should be edited instead. Results include each artifact's id,
  current version and a text snippet; call get_artifact for the HTML.
  """
  use Anubis.Server.Component,
    type: :tool,
    annotations: %{"readOnlyHint" => true, "openWorldHint" => false}

  alias Sideboard.Library
  alias SideboardMCP.{Present, Reply}

  schema do
    field :query, :string, description: "Words to look for; all must appear. Omit to list recent."
    field :folder_id, :integer, description: "Only artifacts directly in this folder"
    field :tags, {:list, :string}, description: "Only artifacts that have all of these tags"

    field :page, :integer,
      description: "Page number, starting at 1. Use next_page with the same filters and limit."

    field :limit, :integer, description: "Maximum results, 1-50 (default 20)"
  end

  @doc "The `Sideboard.Policy` action this tool needs."
  def required_action, do: :read

  @impl true
  def execute(params, frame) do
    Reply.authorized(frame, required_action(), fn scope ->
      opts = [
        folder_id: params[:folder_id],
        tags: params[:tags],
        limit: params[:limit] || 20,
        page: params[:page] || 1
      ]

      page = Library.search_artifacts_page(scope, params[:query] || "", opts)

      Reply.ok(frame, %{
        count: length(page.results),
        total: page.total,
        next_page: page.next_page,
        results: Enum.map(page.results, &Present.search_hit(&1, scope))
      })
    end)
  end
end
