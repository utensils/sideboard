defmodule Sideboard.Agents do
  @moduledoc """
  Agent identities and personal API tokens.

  Tokens are personal and bound to one organization. A token's permissions are
  its scopes intersected with the owner's *current* role, looked up on every
  request, so removing or demoting a member takes effect immediately.
  """

  import Ecto.Query, warn: false

  alias Ecto.Multi
  alias Sideboard.Accounts.{Scope, User}
  alias Sideboard.Agents.{Agent, ApiToken}
  alias Sideboard.{Orgs, Repo}

  # Usage timestamps are informational; don't write on every request.
  @touch_interval 60

  @doc """
  How the UI names an agent: "Claude (Sean's)". The agent's user must be
  loaded.
  """
  def label(%Agent{name: name, user: %User{} = user}),
    do: "#{name} (#{Orgs.display_name(user)}'s)"

  ## API tokens

  def list_api_tokens(%Scope{user: %User{id: user_id}} = scope) do
    from(t in ApiToken,
      where: t.org_id == ^Scope.org_id(scope) and t.user_id == ^user_id and is_nil(t.revoked_at),
      order_by: [desc: t.inserted_at, desc: t.id]
    )
    |> Repo.all()
  end

  def change_api_token(attrs \\ %{}), do: ApiToken.changeset(%ApiToken{}, attrs)

  @doc """
  Creates a token for the scope's user in the scope's org, with its own agent
  identity named after the token. Returns `{:ok, raw_token, token}`; the raw
  token cannot be recovered later.

  Only people create tokens; agents can't mint more of themselves.
  """
  def create_api_token(%Scope{agent: nil, user: %User{} = user, org: %{}} = scope, attrs) do
    {raw, hash} = ApiToken.generate()

    token = %ApiToken{
      org_id: Scope.org_id(scope),
      user_id: user.id,
      token_hash: hash,
      token_prefix: String.slice(raw, 0, 12)
    }

    changeset = ApiToken.changeset(token, attrs)

    with {:ok, checked} <- Ecto.Changeset.apply_action(changeset, :insert) do
      Multi.new()
      |> Multi.insert(:agent, %Agent{
        org_id: Scope.org_id(scope),
        user_id: user.id,
        name: checked.name,
        kind: :api_token
      })
      |> Multi.insert(:token, fn %{agent: agent} ->
        Ecto.Changeset.put_change(changeset, :agent_id, agent.id)
      end)
      |> Repo.transaction()
      |> case do
        {:ok, %{token: token}} -> {:ok, raw, token}
        {:error, _step, changeset, _} -> {:error, changeset}
      end
    end
  end

  def create_api_token(_scope, _attrs), do: {:error, :forbidden}

  def revoke_api_token(%Scope{user: %User{id: user_id}} = scope, id) do
    case Repo.get_by(ApiToken, id: id, org_id: Scope.org_id(scope), user_id: user_id) do
      nil ->
        {:error, :not_found}

      token ->
        token
        |> Ecto.Changeset.change(revoked_at: DateTime.utc_now(:second))
        |> Repo.update()
    end
  end

  @doc """
  Resolves a raw API token to the scope it acts with, or `{:error, :invalid}`
  if it is unknown, revoked, expired or its user has left the org.
  """
  def authenticate_api_token(raw) when is_binary(raw) do
    now = DateTime.utc_now(:second)

    with true <- String.starts_with?(raw, ApiToken.prefix()),
         %ApiToken{} = token <-
           Repo.one(
             from t in ApiToken,
               where: t.token_hash == ^ApiToken.hash(raw) and is_nil(t.revoked_at),
               where: is_nil(t.expires_at) or t.expires_at > ^now,
               preload: [agent: :user]
           ),
         {org, role} <- Orgs.get_user_org(token.agent.user, token.org_id) do
      touch(token, now)

      scope =
        token.agent.user
        |> Scope.for_user()
        |> Scope.put_org(org, role)
        |> Scope.put_agent(token.agent, token.scopes)

      {:ok, scope}
    else
      _ -> {:error, :invalid}
    end
  end

  defp touch(token, now) do
    if stale?(token.last_used_at, now) do
      Repo.update_all(from(t in ApiToken, where: t.id == ^token.id), set: [last_used_at: now])
    end

    if stale?(token.agent.last_seen_at, now) do
      Repo.update_all(from(a in Agent, where: a.id == ^token.agent_id), set: [last_seen_at: now])
    end
  end

  defp stale?(nil, _now), do: true
  defp stale?(at, now), do: DateTime.diff(now, at) >= @touch_interval
end
