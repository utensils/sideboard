defmodule Sideboard.AgentsFixtures do
  @moduledoc """
  Test helpers for agents and personal API tokens.
  """

  alias Sideboard.Agents
  alias Sideboard.Policy

  @doc """
  Creates a token for the member `scope` and returns the raw token.
  """
  def api_token_fixture(scope, attrs \\ %{}) do
    attrs = Enum.into(attrs, %{name: "Claude", scopes: Policy.oauth_scopes()})
    {:ok, raw, _token} = Agents.create_api_token(scope, attrs)
    raw
  end
end
