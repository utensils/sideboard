defmodule Sideboard.OAuth.CIMDTest do
  use ExUnit.Case, async: true

  alias Sideboard.OAuth.CIMD

  @url "https://client.example/oauth/metadata.json"

  defp doc(overrides \\ %{}) do
    Map.merge(
      %{
        "client_id" => @url,
        "client_name" => "Example Agent",
        "redirect_uris" => ["http://127.0.0.1:3000/callback", "https://client.example/cb"],
        "token_endpoint_auth_method" => "none"
      },
      overrides
    )
  end

  defp stub(fun), do: Req.Test.stub(CIMD, fun)

  defp serve(body, headers \\ []) do
    stub(fn conn ->
      # Drop Plug's default `cache-control: max-age=0, …`.
      conn = Plug.Conn.delete_resp_header(conn, "cache-control")
      conn = Enum.reduce(headers, conn, fn {k, v}, c -> Plug.Conn.put_resp_header(c, k, v) end)
      Plug.Conn.send_resp(conn, 200, if(is_binary(body), do: body, else: Jason.encode!(body)))
    end)
  end

  describe "validate_url/1" do
    test "accepts https URLs with a path" do
      assert CIMD.validate_url(@url) == :ok
      assert CIMD.validate_url("https://client.example:8443/meta?v=1") == :ok
    end

    test "rejects URLs breaking the client_id syntax rules" do
      for url <- [
            "http://client.example/meta.json",
            "https://client.example",
            "https://client.example/",
            "https://client.example/meta.json#frag",
            "https://user:pw@client.example/meta.json",
            "https://client.example/a/../meta.json",
            "https://client.example/a/./meta.json",
            "https://client.example/a/%2e%2e/meta.json",
            "client.example/meta.json"
          ] do
        assert CIMD.validate_url(url) == {:error, :invalid_client_id}, url
      end
    end
  end

  describe "fetch/1" do
    test "returns the client attributes from a valid document" do
      serve(doc())

      assert {:ok, attrs, ttl} = CIMD.fetch(@url)
      assert attrs.client_name == "Example Agent"

      assert attrs.redirect_uris == [
               "http://127.0.0.1:3000/callback",
               "https://client.example/cb"
             ]

      assert ttl == 3600
    end

    test "connects to the checked address with the original Host" do
      stub(fn conn ->
        assert conn.host == "93.184.216.34"
        Req.Test.json(conn, doc())
      end)

      assert {:ok, _attrs, _ttl} = CIMD.fetch(@url)
    end

    test "clamps the cache lifetime from Cache-Control" do
      serve(doc(), [{"cache-control", "public, max-age=60"}])
      assert {:ok, _, 300} = CIMD.fetch(@url)

      serve(doc(), [{"cache-control", "max-age=999999"}])
      assert {:ok, _, 86_400} = CIMD.fetch(@url)

      serve(doc(), [{"cache-control", "no-store"}])
      assert {:ok, _, 300} = CIMD.fetch(@url)
    end

    test "rejects a document whose client_id doesn't match the URL" do
      serve(doc(%{"client_id" => "https://evil.example/meta.json"}))
      assert CIMD.fetch(@url) == {:error, :client_id_mismatch}
    end

    test "rejects documents missing required fields" do
      serve(Map.delete(doc(), "client_name"))
      assert CIMD.fetch(@url) == {:error, :invalid_metadata}

      serve(Map.delete(doc(), "redirect_uris"))
      assert CIMD.fetch(@url) == {:error, :invalid_redirect_uri}
    end

    test "rejects redirect URIs that are neither HTTPS nor loopback" do
      for uri <- ["http://client.example/cb", "myapp://callback", "https://client.example/cb#x"] do
        serve(doc(%{"redirect_uris" => [uri]}))
        assert CIMD.fetch(@url) == {:error, :invalid_redirect_uri}, uri
      end
    end

    test "rejects shared secrets" do
      serve(doc(%{"client_secret" => "s3cret"}))
      assert CIMD.fetch(@url) == {:error, :invalid_metadata}

      serve(doc(%{"client_secret_expires_at" => 0}))
      assert CIMD.fetch(@url) == {:error, :invalid_metadata}

      for method <- ["client_secret_basic", "client_secret_post", "private_key_jwt"] do
        serve(doc(%{"token_endpoint_auth_method" => method}))
        assert CIMD.fetch(@url) == {:error, :unsupported_auth_method}
      end
    end

    test "rejects non-JSON, non-object and oversized bodies" do
      serve("<html>hi</html>")
      assert CIMD.fetch(@url) == {:error, :invalid_metadata}

      serve("[1, 2]")
      assert CIMD.fetch(@url) == {:error, :invalid_metadata}

      serve(doc(%{"padding" => String.duplicate("a", 10_000)}))
      assert CIMD.fetch(@url) == {:error, :too_large}
    end

    test "rejects error responses and does not follow redirects" do
      stub(&Plug.Conn.send_resp(&1, 404, "nope"))
      assert CIMD.fetch(@url) == {:error, :fetch_failed}

      stub(fn conn ->
        conn
        |> Plug.Conn.put_resp_header("location", "https://elsewhere.example/meta.json")
        |> Plug.Conn.send_resp(302, "")
      end)

      assert CIMD.fetch(@url) == {:error, :fetch_failed}
    end

    test "refuses private and loopback addresses without fetching" do
      stub(fn _conn -> flunk("must not fetch") end)

      for url <- [
            "https://127.0.0.1/meta.json",
            "https://10.1.2.3/meta.json",
            "https://169.254.169.254/latest/meta-data",
            "https://[::1]/meta.json",
            "https://[::ffff:192.168.0.1]/meta.json"
          ] do
        assert CIMD.fetch(url) == {:error, :private_address}, url
      end
    end
  end
end
