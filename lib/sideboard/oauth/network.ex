defmodule Sideboard.OAuth.Network do
  @moduledoc """
  Guards server-side fetches of client metadata against SSRF: a host is only
  fetched if every address it resolves to is publicly routable.
  """

  import Bitwise

  # Special-purpose ranges (IANA IPv4/IPv6 special-purpose registries) that
  # must never be fetched: unspecified, private, CGNAT, loopback, link-local
  # (cloud metadata lives at 169.254.169.254), documentation, benchmarking,
  # multicast and reserved.
  @blocked_v4 [
    {{0, 0, 0, 0}, 8},
    {{10, 0, 0, 0}, 8},
    {{100, 64, 0, 0}, 10},
    {{127, 0, 0, 0}, 8},
    {{169, 254, 0, 0}, 16},
    {{172, 16, 0, 0}, 12},
    {{192, 0, 0, 0}, 24},
    {{192, 0, 2, 0}, 24},
    {{192, 168, 0, 0}, 16},
    {{198, 18, 0, 0}, 15},
    {{198, 51, 100, 0}, 24},
    {{203, 0, 113, 0}, 24},
    {{224, 0, 0, 0}, 4},
    {{240, 0, 0, 0}, 4}
  ]

  @blocked_v6 [
    {{0, 0, 0, 0, 0, 0, 0, 0}, 128},
    {{0, 0, 0, 0, 0, 0, 0, 1}, 128},
    {{0x100, 0, 0, 0, 0, 0, 0, 0}, 64},
    {{0x2001, 0, 0, 0, 0, 0, 0, 0}, 32},
    {{0x2001, 0xDB8, 0, 0, 0, 0, 0, 0}, 32},
    {{0x2002, 0, 0, 0, 0, 0, 0, 0}, 16},
    {{0xFC00, 0, 0, 0, 0, 0, 0, 0}, 7},
    {{0xFE80, 0, 0, 0, 0, 0, 0, 0}, 10},
    {{0xFF00, 0, 0, 0, 0, 0, 0, 0}, 8}
  ]

  @doc """
  Resolves `host` and returns one of its addresses, or an error if it doesn't
  resolve or any address is private, loopback, link-local or reserved.
  Checking every address stops a name that resolves to both a public and an
  internal address from slipping through.
  """
  @spec resolve_public(String.t()) :: {:ok, :inet.ip_address()} | {:error, atom()}
  def resolve_public(host) when is_binary(host) do
    charhost = String.to_charlist(host)

    addresses =
      case :inet.parse_address(charhost) do
        {:ok, ip} -> [ip]
        {:error, _} -> lookup(charhost, :inet) ++ lookup(charhost, :inet6)
      end

    cond do
      addresses == [] -> {:error, :unresolvable}
      Enum.all?(addresses, &public?/1) -> {:ok, hd(addresses)}
      true -> {:error, :private_address}
    end
  end

  defp lookup(host, family) do
    case :inet.getaddrs(host, family) do
      {:ok, ips} -> ips
      {:error, _} -> []
    end
  end

  @doc """
  True if `ip` is a publicly routable unicast address.
  """
  @spec public?(:inet.ip_address()) :: boolean()
  def public?(ip) when tuple_size(ip) == 4, do: not Enum.any?(@blocked_v4, &in_range?(ip, &1))

  # IPv4-mapped (::ffff:a.b.c.d) and NAT64 (64:ff9b::a.b.c.d) addresses reach
  # the embedded IPv4 address, so judge that.
  def public?({0, 0, 0, 0, 0, 0xFFFF, hi, lo}), do: public?(embedded_v4(hi, lo))
  def public?({0x64, 0xFF9B, 0, 0, 0, 0, hi, lo}), do: public?(embedded_v4(hi, lo))
  def public?(ip) when tuple_size(ip) == 8, do: not Enum.any?(@blocked_v6, &in_range?(ip, &1))

  defp in_range?(ip, {network, prefix}) do
    bits = tuple_size(ip) * if(tuple_size(ip) == 4, do: 8, else: 16)
    shift = bits - prefix
    to_integer(ip) >>> shift == to_integer(network) >>> shift
  end

  defp to_integer(ip) do
    width = if tuple_size(ip) == 4, do: 8, else: 16
    ip |> Tuple.to_list() |> Enum.reduce(0, fn part, acc -> (acc <<< width) + part end)
  end

  defp embedded_v4(hi, lo), do: {hi >>> 8, hi &&& 0xFF, lo >>> 8, lo &&& 0xFF}
end
