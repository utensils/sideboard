defmodule Sideboard.Orgs.Invitation do
  @moduledoc """
  An emailed invitation to join an organization. Only the SHA-256 hash of the
  token is stored; the raw token goes out in the email link.
  """
  use Ecto.Schema
  import Ecto.Changeset

  alias Sideboard.Orgs.Membership

  @validity_days 7

  schema "invitations" do
    field :email, :string
    field :role, Ecto.Enum, values: Membership.roles()
    field :token_hash, :binary, redact: true
    field :expires_at, :utc_datetime
    field :accepted_at, :utc_datetime

    field :delivery_status, Ecto.Enum,
      values: [:unknown, :pending, :sent, :failed],
      default: :pending

    belongs_to :org, Sideboard.Orgs.Organization
    belongs_to :invited_by, Sideboard.Accounts.User

    timestamps(type: :utc_datetime)
  end

  @doc """
  Builds a new invitation and returns `{raw_token, changeset}`.
  """
  def build(org_id, invited_by_id, attrs) do
    raw = :crypto.strong_rand_bytes(32)

    changeset =
      %__MODULE__{
        org_id: org_id,
        invited_by_id: invited_by_id,
        token_hash: hash(raw),
        expires_at: DateTime.add(DateTime.utc_now(:second), @validity_days, :day)
      }
      |> cast(attrs, [:email, :role])
      |> validate_required([:email, :role])
      |> validate_format(:email, ~r/^[^@,;\s]+@[^@,;\s]+$/)
      |> validate_exclusion(:role, [:owner], message: "owners must be promoted after joining")

    {Base.url_encode64(raw, padding: false), changeset}
  end

  def hash(raw), do: :crypto.hash(:sha256, raw)
end
