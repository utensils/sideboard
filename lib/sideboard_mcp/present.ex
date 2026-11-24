defmodule SideboardMCP.Present do
  @moduledoc """
  Compact, JSON-ready maps of Sideboard records for tool results.
  """
  use SideboardWeb, :verified_routes

  alias Sideboard.Agents
  alias Sideboard.Agents.Agent
  alias Sideboard.Orgs

  def artifact(artifact, scope) do
    %{
      id: artifact.id,
      title: artifact.title,
      slug: artifact.slug,
      description: artifact.description,
      folder_id: artifact.folder_id,
      tags: tags(artifact),
      version: artifact.current_version_number,
      metadata_revision: artifact.metadata_revision,
      url: url(~p"/o/#{scope.org.slug}/a/#{artifact.slug}"),
      updated_at: iso(artifact.updated_at)
    }
  end

  def search_hit({artifact, snippet}, scope),
    do: Map.put(artifact(artifact, scope), :snippet, snippet)

  def version(version) do
    %{
      number: version.number,
      change_summary: version.change_summary,
      source: version.source,
      restored_from: version.restored_from_number,
      author: author(version.author_user, version.author_agent),
      created_at: iso(version.inserted_at)
    }
  end

  def comment(comment) do
    base = %{
      id: comment.id,
      body: comment.body,
      author: author(comment.author_user, comment.author_agent),
      created_at: iso(comment.inserted_at)
    }

    if comment.parent_id do
      base
    else
      Map.merge(base, %{
        status: comment.status,
        anchor: anchor(comment),
        resolved_by: author(comment.resolved_by_user, comment.resolved_by_agent),
        resolved_at: iso(comment.resolved_at),
        replies: replies(comment)
      })
    end
  end

  defp anchor(%{anchor_selector: nil, anchor_quote: nil}), do: nil

  defp anchor(comment) do
    %{
      selector: comment.anchor_selector,
      quote: comment.anchor_quote,
      version: comment.anchor_version_number
    }
  end

  defp replies(%{replies: replies}) when is_list(replies), do: Enum.map(replies, &comment/1)
  defp replies(_comment), do: []

  def folder(folder, paths \\ %{}) do
    %{id: folder.id, name: folder.name, parent_id: folder.parent_id, path: paths[folder.id]}
  end

  @doc """
  "Parent/Child" paths for every folder, keyed by id.
  """
  def folder_paths(folders) do
    by_id = Map.new(folders, &{&1.id, &1})
    Map.new(folders, &{&1.id, folder_path(&1, by_id, [])})
  end

  defp folder_path(nil, _by_id, acc), do: Enum.join(acc, "/")

  defp folder_path(folder, by_id, acc) do
    if length(acc) > map_size(by_id),
      do: Enum.join(acc, "/"),
      else: folder_path(by_id[folder.parent_id], by_id, [folder.name | acc])
  end

  @doc """
  Who did something: a person, or an agent acting for one.
  """
  def author(_user, %Agent{} = agent),
    do: %{type: "agent", agent_id: agent.id, name: Agents.label(agent)}

  def author(%{} = user, _agent),
    do: %{type: "user", user_id: user.id, name: Orgs.display_name(user)}

  def author(_user, _agent), do: nil

  defp tags(%{tags: tags}) when is_list(tags), do: Enum.map(tags, & &1.name)
  defp tags(_artifact), do: []

  def iso(nil), do: nil
  def iso(%DateTime{} = at), do: DateTime.to_iso8601(at)
end
