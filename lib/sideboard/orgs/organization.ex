defmodule Sideboard.Orgs.Organization do
  @moduledoc """
  The tenant. Every artifact, folder, tag, comment, theme and grant belongs to
  exactly one organization.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @default_cdns ["cdnjs.cloudflare.com", "cdn.jsdelivr.net", "unpkg.com"]

  schema "organizations" do
    field :name, :string
    field :slug, :string
    field :personal, :boolean, default: false
    field :cdn_allowlist, {:array, :string}, default: @default_cdns

    has_many :memberships, Sideboard.Orgs.Membership, foreign_key: :org_id

    timestamps(type: :utc_datetime)
  end

  def default_cdns, do: @default_cdns

  @doc false
  def create_changeset(org, attrs) do
    org
    |> cast(attrs, [:name, :slug, :personal])
    |> put_default_slug()
    |> validate()
  end

  @doc false
  def update_changeset(org, attrs) do
    org
    |> cast(attrs, [:name, :slug, :cdn_allowlist])
    |> validate()
    |> validate_cdn_hosts()
  end

  defp validate(changeset) do
    changeset
    |> validate_required([:name, :slug])
    |> validate_length(:name, max: 80)
    |> validate_length(:slug, min: 2, max: 48)
    |> validate_format(:slug, ~r/^[a-z0-9]+(?:-[a-z0-9]+)*$/,
      message: "must be lowercase letters, numbers and dashes"
    )
    |> unique_constraint(:slug)
  end

  defp validate_cdn_hosts(changeset) do
    validate_change(changeset, :cdn_allowlist, fn :cdn_allowlist, hosts ->
      if Enum.all?(hosts, &Regex.match?(~r/^[a-z0-9.-]+\.[a-z]{2,}$/, &1)) do
        []
      else
        [cdn_allowlist: "must be bare hostnames like cdn.jsdelivr.net"]
      end
    end)
  end

  defp put_default_slug(changeset) do
    case {get_field(changeset, :slug), get_field(changeset, :name)} do
      {nil, name} when is_binary(name) -> put_change(changeset, :slug, slugify(name))
      _ -> changeset
    end
  end

  @doc """
  Turns arbitrary text into a URL slug with a short random suffix so personal
  workspaces never collide.
  """
  def slugify(text) do
    base =
      text
      |> String.downcase()
      |> String.replace(~r/[^a-z0-9]+/, "-")
      |> String.trim("-")
      |> String.slice(0, 40)
      |> String.trim("-")

    suffix = Base.encode32(:crypto.strong_rand_bytes(3), case: :lower, padding: false)
    if base == "", do: "org-#{suffix}", else: "#{base}-#{suffix}"
  end
end
