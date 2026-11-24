defmodule Sideboard.Repo.Migrations.AddDeliveryStatusToInvitations do
  use Ecto.Migration

  def change do
    alter table(:invitations) do
      add :delivery_status, :string, null: false, default: "unknown"
    end
  end
end
