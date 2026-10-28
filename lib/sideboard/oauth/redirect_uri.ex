defmodule Sideboard.OAuth.RedirectURI do
  @moduledoc """
  Redirect URI rules: every registered URI is HTTPS or loopback HTTP, and a
  request must match a registered URI exactly, except that a loopback URI may
  use any port (RFC 8252 §7.3), since native apps pick one at runtime.
  """

  @loopback_hosts ["localhost", "127.0.0.1", "::1"]

  @doc """
  True if `uri` may be registered as a redirect URI.
  """
  def valid?(uri) when is_binary(uri) do
    case URI.new(uri) do
      {:ok, %URI{fragment: nil, userinfo: nil, host: host, scheme: "https"}}
      when is_binary(host) and host != "" ->
        true

      {:ok, %URI{fragment: nil, userinfo: nil, scheme: "http"} = parsed} ->
        loopback?(parsed)

      _ ->
        false
    end
  end

  def valid?(_uri), do: false

  @doc """
  True if the requested `uri` matches one of the `registered` URIs.
  """
  def allowed?(registered, uri) when is_list(registered) and is_binary(uri) do
    uri in registered or
      (loopback_uri?(uri) and Enum.any?(registered, &same_ignoring_port?(&1, uri)))
  end

  def allowed?(_registered, _uri), do: false

  @doc """
  True if `uri` points at the user's own machine.
  """
  def loopback_uri?(uri) when is_binary(uri) do
    case URI.new(uri) do
      {:ok, %URI{scheme: "http"} = parsed} -> loopback?(parsed)
      _ -> false
    end
  end

  defp loopback?(%URI{host: host}), do: host in @loopback_hosts

  defp same_ignoring_port?(registered, uri) do
    with {:ok, %URI{scheme: "http"} = a} <- URI.new(registered),
         {:ok, b} <- URI.new(uri),
         true <- loopback?(a) do
      %{a | port: nil} == %{b | port: nil}
    else
      _ -> false
    end
  end
end
