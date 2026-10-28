defmodule Sideboard.Slug do
  @moduledoc """
  URL slugs with a short random suffix, so slugs made from the same text never
  collide and don't reveal how many records share a name.
  """

  @doc """
  Turns arbitrary text into a slug such as `"quarterly-report-x3f2a"`, falling
  back to `fallback` when the text has no usable characters.
  """
  def generate(text, fallback \\ "item") do
    base =
      (text || "")
      |> String.downcase()
      |> String.replace(~r/[^a-z0-9]+/, "-")
      |> String.trim("-")
      |> String.slice(0, 40)
      |> String.trim("-")

    suffix = Base.encode32(:crypto.strong_rand_bytes(3), case: :lower, padding: false)
    if base == "", do: "#{fallback}-#{suffix}", else: "#{base}-#{suffix}"
  end
end
