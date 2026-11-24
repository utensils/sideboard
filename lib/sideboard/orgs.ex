defmodule Sideboard.Orgs do
  @moduledoc """
  Organizations, memberships and invitations.

  Functions that act inside an organization take a `%Scope{}` whose `org` is
  set and filter every query by it. Functions that only know the user (such as
  listing a user's organizations) take the user.
  """

  import Ecto.Query, warn: false

  alias Ecto.Multi
  alias Sideboard.Accounts.{Scope, User}
  alias Sideboard.Orgs.{Invitation, Membership, Organization, OrgNotifier}
  alias Sideboard.{Policy, Repo}

  ## Organizations

  @doc """
  Lists the organizations the user belongs to with their role, personal first.
  """
  def list_user_orgs(%User{id: user_id}) do
    from(m in Membership,
      join: o in assoc(m, :org),
      where: m.user_id == ^user_id,
      order_by: [desc: o.personal, asc: o.name],
      select: {o, m.role}
    )
    |> Repo.all()
  end

  @doc """
  Resolves an organization by slug for the user, returning `{org, role}`.
  Returns nil when the org does not exist or the user is not a member.
  """
  def get_user_org_by_slug(%User{id: user_id}, slug) when is_binary(slug) do
    from(m in Membership,
      join: o in assoc(m, :org),
      where: m.user_id == ^user_id and o.slug == ^slug,
      select: {o, m.role}
    )
    |> Repo.one()
  end

  def get_user_org(%User{id: user_id}, org_id) do
    from(m in Membership,
      join: o in assoc(m, :org),
      where: m.user_id == ^user_id and o.id == ^org_id,
      select: {o, m.role}
    )
    |> Repo.one()
  end

  @doc """
  Returns the org a user should land in when no org is chosen: the personal
  workspace if any, else the first one alphabetically.
  """
  def default_user_org(%User{} = user), do: user |> list_user_orgs() |> List.first()

  @doc """
  Creates an organization with `user` as its owner.
  """
  def create_org(%User{} = user, attrs) do
    Multi.new()
    |> Multi.insert(:org, Organization.create_changeset(%Organization{}, attrs))
    |> Multi.insert(:membership, fn %{org: org} ->
      %Membership{org_id: org.id, user_id: user.id, role: :owner}
    end)
    |> Repo.transaction()
    |> case do
      {:ok, %{org: org}} -> {:ok, org}
      {:error, :org, changeset, _} -> {:error, changeset}
    end
  end

  @doc """
  Adds the personal-workspace steps to a registration multi. The previous step
  must be named `:user`.
  """
  def personal_org_multi(multi) do
    multi
    |> Multi.insert(:personal_org, fn %{user: user} ->
      Organization.create_changeset(%Organization{}, %{
        name: personal_org_name(user),
        slug: Organization.slugify(display_name(user)),
        personal: true
      })
    end)
    |> Multi.insert(:personal_membership, fn %{user: user, personal_org: org} ->
      %Membership{org_id: org.id, user_id: user.id, role: :owner}
    end)
  end

  defp personal_org_name(user), do: "#{display_name(user)}'s workspace"

  @doc """
  A short human name for a user: their name, else the local part of the email.
  """
  def display_name(%User{name: name}) when is_binary(name) and name != "", do: name
  def display_name(%User{email: email}), do: email |> String.split("@") |> hd()

  def change_org(%Organization{} = org, attrs \\ %{}),
    do: Organization.update_changeset(org, attrs)

  def update_org(%Scope{} = scope, attrs) do
    with :ok <- Policy.authorize(scope, :manage_org) do
      scope.org
      |> Organization.update_changeset(attrs)
      |> Repo.update()
    end
  end

  ## Memberships

  def membership_role(%Scope{user: %{id: user_id}, org: %{id: org_id}}) do
    Repo.one(
      from m in Membership, where: m.user_id == ^user_id and m.org_id == ^org_id, select: m.role
    )
  end

  def subscribe_memberships(%User{id: id}) do
    Phoenix.PubSub.subscribe(Sideboard.PubSub, "user:#{id}:memberships")
  end

  defp broadcast_membership({:ok, membership} = result) do
    Phoenix.PubSub.broadcast(
      Sideboard.PubSub,
      "user:#{membership.user_id}:memberships",
      {:membership_changed, membership.org_id}
    )

    result
  end

  defp broadcast_membership(result), do: result

  def list_members(%Scope{} = scope) do
    with :ok <- Policy.authorize(scope, :read) do
      from(m in Membership,
        where: m.org_id == ^Scope.org_id(scope),
        join: u in assoc(m, :user),
        order_by: [asc: u.email],
        preload: [user: u]
      )
      |> Repo.all()
    end
  end

  defp get_membership(%Scope{} = scope, id) do
    case Repo.get_by(Membership, id: id, org_id: Scope.org_id(scope)) do
      nil -> {:error, :not_found}
      membership -> {:ok, membership}
    end
  end

  @doc """
  Changes a member's role. Only owners may grant or remove the owner role, and
  an organization always keeps at least one owner.
  """
  def update_member_role(%Scope{} = scope, membership_id, role) do
    with {:ok, role} <- to_role(role) do
      change_membership(scope, membership_id, role)
    end
  end

  def remove_member(%Scope{} = scope, membership_id) do
    change_membership(scope, membership_id, nil)
  end

  defp change_membership(scope, membership_id, role) do
    with :ok <- Policy.authorize(scope, :manage_members) do
      Repo.transact(fn -> change_membership_under_lock(scope, membership_id, role) end)
      |> broadcast_membership()
    end
  end

  defp change_membership_under_lock(scope, membership_id, role) do
    # All role changes in this workspace queue on the same row. Read the
    # actor, target and owner count only after previous writers commit.
    Repo.one(
      from o in Organization,
        where: o.id == ^Scope.org_id(scope),
        select: o.id,
        lock: "FOR NO KEY UPDATE"
    )

    current = %{scope | role: membership_role(scope)}

    with :ok <- Policy.authorize(current, :manage_members),
         {:ok, member} <- get_membership(current, membership_id),
         :ok <- check_owner_change(current, member, role) do
      persist_role(member, role)
    end
  end

  defp persist_role(member, nil), do: Repo.delete(member)

  defp persist_role(member, role),
    do: member |> Membership.changeset(%{role: role}) |> Repo.update()

  defp check_owner_change(scope, membership, new_role) do
    touches_owner = membership.role == :owner or new_role == :owner

    cond do
      touches_owner and scope.role != :owner ->
        {:error, :forbidden}

      membership.role == :owner and new_role != :owner and owner_count(scope) <= 1 ->
        {:error, :last_owner}

      true ->
        :ok
    end
  end

  defp owner_count(scope) do
    Repo.aggregate(
      from(m in Membership, where: m.org_id == ^Scope.org_id(scope) and m.role == :owner),
      :count
    )
  end

  defp to_role(role) do
    case Enum.find(Membership.roles(), &(&1 == role or Atom.to_string(&1) == role)) do
      nil -> {:error, :invalid_role}
      role -> {:ok, role}
    end
  end

  ## Invitations

  def list_pending_invitations(%Scope{} = scope) do
    with :ok <- Policy.authorize(scope, :manage_members) do
      now = DateTime.utc_now()

      from(i in Invitation,
        where: i.org_id == ^Scope.org_id(scope) and is_nil(i.accepted_at) and i.expires_at > ^now,
        order_by: [desc: i.inserted_at]
      )
      |> Repo.all()
    end
  end

  def change_invitation(attrs \\ %{}) do
    {_token, changeset} = Invitation.build(nil, nil, attrs)
    changeset
  end

  @doc """
  Creates an invitation and emails a link built by `url_fun.(raw_token)`.
  """
  def invite(%Scope{} = scope, attrs, url_fun) when is_function(url_fun, 1) do
    with :ok <- Policy.authorize(scope, :manage_members) do
      {token, changeset} = Invitation.build(Scope.org_id(scope), scope.user.id, attrs)

      with {:ok, invitation} <- Repo.insert(changeset) do
        deliver_invitation(scope, invitation, url_fun.(token))
      end
    end
  end

  @doc "Resends a pending invitation without invalidating previously emailed links."
  def resend_invitation(%Scope{} = scope, invitation_id, url_fun) do
    with :ok <- Policy.authorize(scope, :manage_members) do
      query =
        from(i in Invitation,
          where: i.org_id == ^Scope.org_id(scope) and i.id == ^invitation_id,
          where: is_nil(i.accepted_at) and i.expires_at > ^DateTime.utc_now()
        )

      case Repo.one(query) do
        nil ->
          {:error, :not_found}

        invitation ->
          # The original raw token is never stored. Authenticate the same invitation
          # hash on resend, so retries share its expiry and revocation state.
          token =
            Phoenix.Token.sign(SideboardWeb.Endpoint, "invitation-resend", invitation.token_hash)

          deliver_invitation(scope, invitation, url_fun.(token))
      end
    end
  end

  defp deliver_invitation(scope, invitation, url) do
    result = OrgNotifier.deliver_invitation(invitation, scope.org, scope.user, url)
    pending = from(i in Invitation, where: i.id == ^invitation.id and is_nil(i.accepted_at))

    case result do
      {:ok, _} ->
        Repo.update_all(pending, set: [delivery_status: :sent])
        {:ok, %{invitation | delivery_status: :sent}}

      {:error, _reason} ->
        # A failed retry does not undo a previously accepted delivery.
        Repo.update_all(from(i in pending, where: i.delivery_status != :sent),
          set: [delivery_status: :failed]
        )

        {:error, :delivery_failed}
    end
  end

  def revoke_invitation(%Scope{} = scope, invitation_id) do
    with :ok <- Policy.authorize(scope, :manage_members) do
      case Repo.get_by(Invitation, id: invitation_id, org_id: Scope.org_id(scope)) do
        nil -> {:error, :not_found}
        invitation -> Repo.delete(invitation)
      end
    end
  end

  @doc """
  Looks up a pending, unexpired invitation by its raw token.
  """
  def get_invitation_by_token(token) when is_binary(token) do
    with {:ok, hash} <- invitation_hash(token),
         %Invitation{} = invitation <-
           Repo.one(
             from i in Invitation,
               where:
                 i.token_hash == ^hash and is_nil(i.accepted_at) and
                   i.expires_at > ^DateTime.utc_now(),
               preload: [:org, :invited_by]
           ) do
      {:ok, invitation}
    else
      _ -> {:error, :not_found}
    end
  end

  defp invitation_hash(token) do
    case Base.url_decode64(token, padding: false) do
      {:ok, raw} when byte_size(raw) == 32 ->
        {:ok, Invitation.hash(raw)}

      _ ->
        Phoenix.Token.verify(SideboardWeb.Endpoint, "invitation-resend", token,
          max_age: 7 * 86_400
        )
    end
  end

  @doc """
  Accepts an invitation for the logged-in user. The invitation email must match
  the user's email so a forwarded link cannot be used by someone else.
  """
  def accept_invitation(%User{} = user, token) do
    with {:ok, invitation} <- get_invitation_by_token(token),
         :ok <- check_invitation_email(invitation, user) do
      Multi.new()
      |> Multi.update(
        :invitation,
        Ecto.Changeset.change(invitation, accepted_at: DateTime.utc_now(:second))
      )
      |> Multi.insert(
        :membership,
        %Membership{org_id: invitation.org_id, user_id: user.id, role: invitation.role},
        on_conflict: :nothing,
        conflict_target: [:org_id, :user_id]
      )
      |> Repo.transaction()
      |> case do
        {:ok, _} -> {:ok, invitation.org}
        {:error, _step, reason, _} -> {:error, reason}
      end
    end
  end

  defp check_invitation_email(invitation, user) do
    if String.downcase(invitation.email) == String.downcase(user.email),
      do: :ok,
      else: {:error, :email_mismatch}
  end
end
