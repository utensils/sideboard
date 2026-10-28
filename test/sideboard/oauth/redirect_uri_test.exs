defmodule Sideboard.OAuth.RedirectURITest do
  use ExUnit.Case, async: true

  alias Sideboard.OAuth.RedirectURI

  test "only HTTPS and loopback HTTP URIs can be registered" do
    for uri <- [
          "https://app.example/cb",
          "http://localhost:3000/cb",
          "http://127.0.0.1/cb",
          "http://[::1]:8080/cb"
        ] do
      assert RedirectURI.valid?(uri), uri
    end

    for uri <- [
          "http://app.example/cb",
          "myapp://cb",
          "https://app.example/cb#frag",
          "https://user@app.example/cb",
          "javascript:alert(1)",
          "",
          nil
        ] do
      refute RedirectURI.valid?(uri), inspect(uri)
    end
  end

  test "requests must match exactly" do
    registered = ["https://app.example/cb"]
    assert RedirectURI.allowed?(registered, "https://app.example/cb")
    refute RedirectURI.allowed?(registered, "https://app.example/cb/")
    refute RedirectURI.allowed?(registered, "https://app.example/cb?x=1")
    refute RedirectURI.allowed?(registered, "https://APP.example/cb")
    refute RedirectURI.allowed?(registered, "https://app.example:8443/cb")
  end

  test "loopback URIs may use any port, but nothing else may differ" do
    registered = ["http://127.0.0.1/callback", "http://localhost:3000/cb"]
    assert RedirectURI.allowed?(registered, "http://127.0.0.1:51234/callback")
    assert RedirectURI.allowed?(registered, "http://localhost:9999/cb")
    refute RedirectURI.allowed?(registered, "http://127.0.0.1:51234/other")
    refute RedirectURI.allowed?(registered, "http://localhost:9999/callback")
    refute RedirectURI.allowed?(["https://app.example/cb"], "http://localhost/cb")
  end
end
