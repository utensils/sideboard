defmodule Sideboard.Library.Folder do
  @moduledoc """
  A folder in an organization's library. Folders nest through `parent_id`;
  root folders have no parent.
  """
  use Ecto.Schema
  import Ecto.Changeset

  schema "folders" do
    field :name, :string
    field :position, :integer, default: 0
    field :org_id, :id

    belongs_to :parent, __MODULE__

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(folder, attrs) do
    folder
    |> cast(attrs, [:name, :parent_id, :position])
    |> update_change(:name, &String.trim/1)
    |> validate_required([:name])
    |> validate_length(:name, max: 80)
    |> validate_format(:name, ~r/^[^\/]+$/, message: "can't contain /")
    |> foreign_key_constraint(:parent_id)
    |> unique_constraint([:org_id, :parent_id, :name],
      message: "a folder with this name already exists here",
      error_key: :name
    )
  end
end
