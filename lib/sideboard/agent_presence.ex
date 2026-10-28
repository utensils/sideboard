defmodule Sideboard.AgentPresence do
  @moduledoc """
  Shows agents working on an artifact in the same presence list as people.

  MCP requests are short-lived processes, so they can't hold a presence
  themselves. Instead each tool call `touch/3`es this per-node server, which
  tracks the agent under its own pid and untracks it after `@ttl` without
  another touch. Agents appear as `"agent:<id>"` with `kind: :agent` and an
  `action` (`:reading`, `:editing` or `:commenting`).
  """
  use GenServer

  alias Sideboard.Accounts.Scope
  alias Sideboard.Agents
  alias SideboardWeb.Presence

  @ttl :timer.minutes(2)

  def start_link(opts), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  @doc """
  Records that the scope's agent is `action`-ing `artifact_id`. A no-op for
  people (their LiveView tracks them) and for unknown artifacts.
  """
  def touch(%Scope{agent: %{} = agent, user: user}, artifact_id, action)
      when is_integer(artifact_id) and action in [:reading, :editing, :commenting] do
    label = Agents.label(%{agent | user: user})
    GenServer.cast(__MODULE__, {:touch, artifact_id, agent.id, label, action})
  end

  def touch(_scope, _artifact_id, _action), do: :ok

  @impl true
  def init(opts), do: {:ok, %{timers: %{}, ttl: Keyword.get(opts, :ttl, @ttl)}}

  @impl true
  def handle_cast({:touch, artifact_id, agent_id, label, action}, state) do
    key = {artifact_id, agent_id}
    topic = Presence.topic(artifact_id)
    meta = %{name: label, kind: :agent, action: action}

    case Map.pop(state.timers, key) do
      {nil, _timers} ->
        Presence.track(self(), topic, "agent:#{agent_id}", meta)

      {timer, _timers} ->
        Process.cancel_timer(timer) && Presence.update(self(), topic, "agent:#{agent_id}", meta)
    end

    timer = Process.send_after(self(), {:expire, key}, state.ttl)
    {:noreply, put_in(state.timers[key], timer)}
  end

  @impl true
  def handle_info({:expire, {artifact_id, agent_id} = key}, state) do
    Presence.untrack(self(), Presence.topic(artifact_id), "agent:#{agent_id}")
    {:noreply, %{state | timers: Map.delete(state.timers, key)}}
  end
end
