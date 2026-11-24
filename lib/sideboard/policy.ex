defmodule Sideboard.Policy do
  @moduledoc """
  The single place that decides what a scope may do.

  Effective permission is the intersection of the member's role and, for agents,
  the OAuth scopes granted to the token. A viewer can never write, however
  broad the token's scopes are.

  | action            | minimum role | agent scope       |
  |-------------------|--------------|-------------------|
  | `:read`           | viewer       | `artifacts:read`  |
  | `:comment`        | viewer       | `comments:write`  |
  | `:write`          | editor       | `artifacts:write` |
  | `:manage_members` | admin        | never             |
  | `:manage_org`     | admin        | never             |
  | `:delete_org`     | owner        | never             |
  """

  alias Sideboard.Accounts.Scope

  @rank %{viewer: 0, editor: 1, admin: 2, owner: 3}

  @min_role %{
    read: :viewer,
    comment: :viewer,
    write: :editor,
    manage_members: :admin,
    manage_org: :admin,
    delete_org: :owner
  }

  @agent_scope %{
    read: "artifacts:read",
    comment: "comments:write",
    write: "artifacts:write"
  }

  @oauth_scopes ["artifacts:read", "artifacts:write", "comments:write"]

  def oauth_scopes, do: @oauth_scopes

  @doc """
  Returns the OAuth scope an agent needs for `action`, or nil if agents can
  never perform it.
  """
  def required_scope(action), do: Map.get(@agent_scope, action)

  @spec authorize(Scope.t() | nil, atom()) :: :ok | {:error, :forbidden | :insufficient_scope}
  def authorize(%Scope{org: %{}, role: role} = scope, action)
      when is_map_key(@min_role, action) and is_map_key(@rank, role) do
    cond do
      @rank[role] < @rank[@min_role[action]] -> {:error, :forbidden}
      scope.grants == nil -> :ok
      required_scope(action) in scope.grants -> :ok
      required_scope(action) == nil -> {:error, :forbidden}
      true -> {:error, :insufficient_scope}
    end
  end

  def authorize(_scope, _action), do: {:error, :forbidden}

  def can?(scope, action), do: authorize(scope, action) == :ok

  def role_at_least?(role, min), do: @rank[role] >= @rank[min]
end
