defmodule Sideboard.TestResolver do
  @moduledoc """
  Stands in for DNS in tests: names resolve to a documentation-adjacent public
  address, while IP literals go through the real `Sideboard.OAuth.Network`
  checks.
  """

  alias Sideboard.OAuth.Network

  def resolve_public(host) do
    case :inet.parse_address(String.to_charlist(host)) do
      {:ok, _ip} -> Network.resolve_public(host)
      {:error, _} -> {:ok, {93, 184, 216, 34}}
    end
  end
end
