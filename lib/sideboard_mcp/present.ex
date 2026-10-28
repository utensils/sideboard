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
      url: url(~p"/o/#{scope.org.slug}/a/#{artifact.slug}"),
      updated_at: iso(artifact.updated_at)
    }
  end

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

  def folder(folder) do
    %{id: folder.id, name: folder.name, parent_id: folder.parent_id}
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
