defmodule Sideboard.OAuth.NetworkTest do
  use ExUnit.Case, async: true

  alias Sideboard.OAuth.Network

  defp ip(string) do
    {:ok, ip} = :inet.parse_address(String.to_charlist(string))
    ip
  end

  test "public unicast addresses are allowed" do
    for addr <- ["93.184.216.34", "8.8.8.8", "172.32.0.1", "100.128.0.1", "2606:4700::1111"] do
      assert Network.public?(ip(addr)), addr
    end
  end

  test "private, loopback, link-local and reserved addresses are refused" do
    for addr <- [
          "0.0.0.0",
          "10.0.0.1",
          "100.64.0.1",
          "127.0.0.1",
          "169.254.169.254",
          "172.16.0.1",
          "172.31.255.255",
          "192.168.1.1",
          "192.0.0.8",
          "198.18.0.1",
          "224.0.0.1",
          "255.255.255.255",
          "::",
          "::1",
          "fc00::1",
          "fd12:3456::1",
          "fe80::1",
          "ff02::1",
          "2001:db8::1",
          "::ffff:127.0.0.1",
          "::ffff:10.0.0.1",
          "64:ff9b::a00:1"
        ] do
      refute Network.public?(ip(addr)), addr
    end
  end

  test "IP literals are judged without DNS" do
    assert Network.resolve_public("10.0.0.1") == {:error, :private_address}
    assert Network.resolve_public("93.184.216.34") == {:ok, {93, 184, 216, 34}}
  end

  test "names that don't resolve are refused" do
    assert Network.resolve_public("nonexistent.invalid") == {:error, :unresolvable}
  end
end
