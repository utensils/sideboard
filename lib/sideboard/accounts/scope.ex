defmodule Sideboard.Accounts.Scope do
  @moduledoc """
  Who is calling, in which organization, with which permissions.

  Every context function takes a scope as its first argument and filters by
  `scope.org.id`. Humans have `agent: nil` and `grants: nil`, so their role alone
  decides what they can do. Agents (OAuth clients or personal API tokens) also
  carry `grants`, the OAuth scopes they were given, and `Sideboard.Policy` checks
  both.
  """

  alias Sideboard.Accounts.User
  alias Sideboard.Orgs.Organization

  @type role :: :owner | :admin | :editor | :viewer

  @type t :: %__MODULE__{
          user: User.t() | nil,
          org: Organization.t() | nil,
          role: role() | nil,
          agent: struct() | nil,
          grants: [String.t()] | nil
        }

  defstruct user: nil, org: nil, role: nil, agent: nil, grants: nil

  @doc """
  Creates a scope for the given user, without an organization.

  Returns nil if no user is given.
  """
  def for_user(%User{} = user), do: %__MODULE__{user: user}
  def for_user(nil), do: nil

  @doc """
  Puts the organization and the user's role in it on the scope.
  """
  def put_org(%__MODULE__{} = scope, %Organization{} = org, role) when is_atom(role) do
    %{scope | org: org, role: role}
  end

  @doc """
  Marks the scope as an agent acting for the user with the given OAuth scopes.
  """
  def put_agent(%__MODULE__{} = scope, agent, grants) when is_list(grants) do
    %{scope | agent: agent, grants: grants}
  end

  def org_id(%__MODULE__{org: %Organization{id: id}}), do: id
end
