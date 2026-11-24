defmodule Sideboard.OrgOwnerConcurrencyTest do
  use ExUnit.Case, async: false

  import Ecto.Query
  import Sideboard.OrgsFixtures

  alias Ecto.Adapters.SQL.Sandbox
  alias Sideboard.Accounts.User
  alias Sideboard.Orgs
  alias Sideboard.Orgs.Organization
  alias Sideboard.Repo

  test "competing owner changes serialize and recheck the waiting owner's authority" do
    supervisor = start_supervised!(Task.Supervisor)

    {owner, other, owner_member, other_member} =
      Sandbox.unboxed_run(Repo, fn ->
        owner = org_scope_fixture()
        other = member_scope_fixture(owner.org, :owner)
        users = [owner.user, other.user]
        org_ids = for user <- users, {org, _role} <- Orgs.list_user_orgs(user), do: org.id
        user_ids = Enum.map(users, & &1.id)

        on_exit(fn ->
          Sandbox.unboxed_run(Repo, fn ->
            Repo.delete_all(from o in Organization, where: o.id in ^org_ids)
            Repo.delete_all(from u in User, where: u.id in ^user_ids)
          end)
        end)

        members = Map.new(Orgs.list_members(owner), &{&1.user_id, &1.id})
        {owner, other, members[owner.user.id], members[other.user.id]}
      end)

    Sandbox.unboxed_run(Repo, fn ->
      assert {:ok, _} =
               Repo.transact(fn ->
                 {:ok, demoted} = Orgs.update_member_role(owner, other_member, :viewer)

                 # The first change is uncommitted. On a separate connection the
                 # second owner can still see two owners, but cannot remove one.
                 competing =
                   Task.Supervisor.async_nolink(supervisor, fn ->
                     Sandbox.unboxed_run(Repo, fn ->
                       try do
                         Repo.transact(fn ->
                           Repo.query!("SET LOCAL lock_timeout = '250ms'")
                           Orgs.remove_member(other, owner_member)
                         end)
                       rescue
                         e in Postgrex.Error -> e.postgres.code
                       end
                     end)
                   end)

                 assert Task.await(competing) == :lock_not_available
                 {:ok, demoted}
               end)

      assert {:error, :forbidden} = Orgs.remove_member(other, owner_member)
      assert {_, :owner} = Orgs.get_user_org(owner.user, owner.org.id)
    end)
  end
end
