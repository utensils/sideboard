defmodule Sideboard.Themes.Theme do
  @moduledoc """
  A workspace's overrides of the default design tokens. Only tokens that
  differ from the defaults are stored; see `Sideboard.Themes`.
  """
  use Ecto.Schema

  schema "themes" do
    field :org_id, :id
    field :shared, :map, default: %{}
    field :light, :map, default: %{}
    field :dark, :map, default: %{}

    timestamps(type: :utc_datetime)
  end
end
