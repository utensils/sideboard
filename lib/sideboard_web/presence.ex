defmodule SideboardWeb.Presence do
  @moduledoc """
  Who is looking at an artifact right now: people with the artifact open
  (tracked by their LiveView) and agents working on it over MCP (tracked by
  `Sideboard.AgentPresence`), in one list per artifact.

  Keys are `"user:<id>"` or `"agent:<id>"`; metas carry a display `name`,
  `kind` (`:user` or `:agent`) and `action` (`:viewing`, `:editing`,
  `:reading`).
  """
  use Phoenix.Presence, otp_app: :sideboard, pubsub_server: Sideboard.PubSub

  def topic(artifact_id), do: "presence:artifact:#{artifact_id}"

  @doc "The caller’s currently open editor sessions for this artifact."
  def editing_sessions(artifact_id, user_id) do
    case get_by_key(topic(artifact_id), "user:#{user_id}") do
      %{metas: metas} -> for %{action: :editing, draft_session: key} <- metas, do: key
      _ -> []
    end
  end

  @doc """
  Everyone present on an artifact, one entry per person or agent, people
  first. A person with several tabs open counts once, as editing if any tab
  is.
  """
  def list_present(artifact_id) do
    artifact_id
    |> topic()
    |> list()
    |> Enum.map(fn {key, %{metas: metas}} ->
      meta = Enum.find(metas, hd(metas), &(&1.action == :editing))
      Map.put(meta, :key, key)
    end)
    |> Enum.sort_by(&{&1.kind != :user, &1.name})
  end
end
