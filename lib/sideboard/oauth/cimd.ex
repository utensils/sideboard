defmodule Sideboard.OAuth.CIMD do
  @moduledoc """
  Client ID Metadata Documents (draft-ietf-oauth-client-id-metadata-document):
  a client's `client_id` is an HTTPS URL serving its metadata as JSON.

  Fetches are hardened against SSRF: the host must resolve only to public
  addresses, the connection is pinned to the address that was checked (so a
  second DNS answer can't redirect it), redirects aren't followed, and the
  response is capped in time and size.
  """

  alias Sideboard.OAuth.{Network, RedirectURI}

  @max_bytes 8 * 1024
  @timeout 5_000

  # The consent page is a GET followed by a POST, which must see the same
  # document, so cache for at least a few minutes whatever the headers say.
  @min_ttl 5 * 60
  @default_ttl 60 * 60
  @max_ttl 24 * 60 * 60

  @doc """
  True if `client_id` should be treated as a metadata document URL.
  """
  def client_id_url?(client_id),
    do: is_binary(client_id) and String.starts_with?(client_id, "https://")

  @doc """
  Checks the URL syntax rules for a CIMD `client_id`: https, a path, and no
  fragment, credentials or dot segments.
  """
  def validate_url(url) when is_binary(url) do
    case URI.new(url) do
      {:ok, %URI{scheme: "https", host: host, path: path, fragment: nil, userinfo: nil}}
      when is_binary(host) and host != "" and is_binary(path) and path != "/" ->
        if byte_size(url) <= 2048 and not dot_segments?(path),
          do: :ok,
          else: {:error, :invalid_client_id}

      _ ->
        {:error, :invalid_client_id}
    end
  end

  def validate_url(_url), do: {:error, :invalid_client_id}

  defp dot_segments?(path) do
    path
    |> String.split("/")
    |> Enum.any?(&(URI.decode(&1) in [".", ".."]))
  end

  @doc """
  Fetches and validates the metadata document at `url`. Returns the client
  attributes and how many seconds they may be cached.
  """
  @spec fetch(String.t()) :: {:ok, map(), pos_integer()} | {:error, atom()}
  def fetch(url) do
    with :ok <- validate_url(url),
         %URI{host: host} = uri = URI.parse(url),
         {:ok, ip} <- resolver().resolve_public(host),
         {:ok, resp} <- get(uri, ip),
         {:ok, doc} <- decode(resp),
         {:ok, attrs} <- validate(doc, url) do
      {:ok, attrs, ttl(resp)}
    end
  end

  defp resolver do
    Application.get_env(:sideboard, __MODULE__, [])
    |> Keyword.get(:resolver, Network)
  end

  defp get(%URI{host: host} = uri, ip) do
    pinned = URI.to_string(%{uri | host: ip |> :inet.ntoa() |> to_string()})

    extra = Application.get_env(:sideboard, __MODULE__, []) |> Keyword.get(:req_options, [])

    [
      url: pinned,
      headers: [accept: "application/json"],
      redirect: false,
      retry: false,
      decode_body: false,
      receive_timeout: @timeout,
      connect_options: [
        hostname: host,
        timeout: @timeout,
        transport_opts: if(tuple_size(ip) == 8, do: [inet6: true], else: [])
      ],
      into: &cap_body/2
    ]
    |> Keyword.merge(extra)
    |> Req.get()
    |> case do
      {:ok, %Req.Response{status: 200} = resp} ->
        if resp.private[:too_large], do: {:error, :too_large}, else: {:ok, resp}

      {:ok, %Req.Response{}} ->
        {:error, :fetch_failed}

      {:error, _exception} ->
        {:error, :fetch_failed}
    end
  end

  # Stops reading once the body passes the cap, rather than measuring it after
  # the download.
  defp cap_body({:data, data}, {req, resp}) do
    body = (resp.body || "") <> data

    if byte_size(body) > @max_bytes do
      {:halt, {req, %{resp | body: "", private: Map.put(resp.private, :too_large, true)}}}
    else
      {:cont, {req, %{resp | body: body}}}
    end
  end

  defp decode(%Req.Response{body: body}) do
    case Jason.decode(body || "") do
      {:ok, %{} = doc} -> {:ok, doc}
      _ -> {:error, :invalid_metadata}
    end
  end

  @doc """
  Validates a metadata document fetched from `url` and returns the client
  attributes to store.
  """
  def validate(doc, url) do
    with :ok <- check(doc["client_id"] == url, :client_id_mismatch),
         :ok <-
           check(
             is_binary(doc["client_name"]) and String.trim(doc["client_name"]) != "",
             :invalid_metadata
           ),
         :ok <- check(valid_redirect_uris?(doc["redirect_uris"]), :invalid_redirect_uri),
         :ok <- check(not Map.has_key?(doc, "client_secret"), :invalid_metadata),
         :ok <- check(not Map.has_key?(doc, "client_secret_expires_at"), :invalid_metadata),
         :ok <-
           check(doc["token_endpoint_auth_method"] in [nil, "none"], :unsupported_auth_method),
         :ok <- check(includes?(doc["grant_types"], "authorization_code"), :invalid_metadata),
         :ok <- check(includes?(doc["response_types"], "code"), :invalid_metadata) do
      {:ok,
       %{
         client_name: doc["client_name"] |> String.trim() |> String.slice(0, 100),
         client_uri:
           if(is_binary(doc["client_uri"]), do: String.slice(doc["client_uri"], 0, 500)),
         redirect_uris: doc["redirect_uris"],
         metadata:
           Map.take(
             doc,
             ~w(grant_types response_types application_type software_id software_version)
           )
       }}
    end
  end

  defp check(true, _reason), do: :ok
  defp check(false, reason), do: {:error, reason}

  defp valid_redirect_uris?([_ | _] = uris), do: Enum.all?(uris, &RedirectURI.valid?/1)
  defp valid_redirect_uris?(_uris), do: false

  defp includes?(nil, _value), do: true
  defp includes?(list, value) when is_list(list), do: value in list
  defp includes?(_other, _value), do: false

  defp ttl(resp) do
    directives =
      resp
      |> Req.Response.get_header("cache-control")
      |> Enum.flat_map(&String.split(&1, ","))
      |> Enum.map(&(&1 |> String.trim() |> String.downcase()))

    max_age =
      Enum.find_value(directives, fn
        "max-age=" <> secs ->
          case Integer.parse(secs) do
            {n, ""} -> n
            _ -> nil
          end

        _ ->
          nil
      end)

    cond do
      Enum.any?(directives, &(&1 in ["no-store", "no-cache"])) -> @min_ttl
      max_age -> max_age |> max(@min_ttl) |> min(@max_ttl)
      true -> @default_ttl
    end
  end
end
