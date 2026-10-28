defmodule Sideboard.Orgs.Membership do
  @moduledoc """
  Joins a user to an organization with a role.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @roles [:owner, :admin, :editor, :viewer]

  schema "memberships" do
    field :role, Ecto.Enum, values: @roles

    belongs_to :org, Sideboard.Orgs.Organization
    belongs_to :user, Sideboard.Accounts.User

    timestamps(type: :utc_datetime)
  end

  def roles, do: @roles

  @doc false
  def changeset(membership, attrs) do
    membership
    |> cast(attrs, [:role])
    |> validate_required([:role])
    |> unique_constraint([:org_id, :user_id])
  end
end
