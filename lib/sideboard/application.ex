defmodule Sideboard.Application do
  # See https://elixir.hexdocs.pm/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      SideboardWeb.Telemetry,
      Sideboard.Repo,
      {DNSCluster, query: Application.get_env(:sideboard, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: Sideboard.PubSub},
      SideboardWeb.Presence,
      Sideboard.AgentPresence,
      # Mounted in the router at /mcp. `start: true` because anubis otherwise
      # skips the transport when Phoenix isn't serving (tests, releases' eval).
      {SideboardMCP.Server, transport: {:streamable_http, start: true}},
      # Start to serve requests, typically the last entry
      SideboardWeb.Endpoint
    ]

    # See https://elixir.hexdocs.pm/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: Sideboard.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    SideboardWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
