defmodule Sideboard.Accounts.UserIdentity do
  @moduledoc """
  A linked third-party login (GitHub, Google) for a user.
  """
  use Ecto.Schema
  import Ecto.Changeset

  schema "user_identities" do
    field :provider, :string
    field :uid, :string
    field :email, :string

    belongs_to :user, Sideboard.Accounts.User

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(identity, attrs) do
    identity
    |> cast(attrs, [:provider, :uid, :email])
    |> validate_required([:provider, :uid])
    |> unique_constraint([:provider, :uid])
  end
end
