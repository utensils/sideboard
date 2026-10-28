defmodule Sideboard.OAuthFixtures do
  @moduledoc """
  Test helpers for OAuth clients, PKCE and issued tokens.
  """

  alias Sideboard.OAuth
  alias Sideboard.Policy

  @cimd_url "https://client.example/oauth/metadata.json"
  @redirect_uri "http://127.0.0.1:4567/callback"

  def cimd_url, do: @cimd_url
  def redirect_uri, do: @redirect_uri

  @doc """
  Serves a client metadata document for `cimd_url/0` from the Req.Test stub.
  """
  def stub_cimd(overrides \\ %{}) do
    doc =
      Map.merge(
        %{
          "client_id" => @cimd_url,
          "client_name" => "Example Agent",
          "redirect_uris" => ["http://127.0.0.1/callback"],
          "token_endpoint_auth_method" => "none"
        },
        overrides
      )

    Req.Test.stub(Sideboard.OAuth.CIMD, &Req.Test.json(&1, doc))
  end

  def pkce_pair do
    verifier = Base.url_encode64(:crypto.strong_rand_bytes(32), padding: false)
    {verifier, Base.url_encode64(:crypto.hash(:sha256, verifier), padding: false)}
  end

  def dcr_client_fixture(attrs \\ %{}) do
    {:ok, client} =
      OAuth.register_client(
        Map.merge(
          %{"client_name" => "Test Agent", "redirect_uris" => ["http://127.0.0.1/callback"]},
          attrs
        )
      )

    client
  end

  @doc """
  Authorization request params for `client_id`.
  """
  def authorize_params(client_id, challenge, overrides \\ %{}) do
    Map.merge(
      %{
        "response_type" => "code",
        "client_id" => client_id,
        "redirect_uri" => @redirect_uri,
        "state" => "st-#{System.unique_integer([:positive])}",
        "code_challenge" => challenge,
        "code_challenge_method" => "S256",
        "resource" => SideboardMCP.resource_url(),
        "scope" => Enum.join(Policy.oauth_scopes(), " ")
      },
      overrides
    )
  end

  @doc """
  Runs the authorization code flow for the member `scope` without HTTP and
  returns the token response plus the client.
  """
  def oauth_tokens_fixture(scope, opts \\ []) do
    client = opts[:client] || dcr_client_fixture()
    {verifier, challenge} = pkce_pair()
    params = authorize_params(client.client_id, challenge)

    {:ok, request} = OAuth.validate_authorization_request(params)

    {:ok, code} =
      OAuth.authorize(scope.user, scope.org.id, request, opts[:scopes] || Policy.oauth_scopes())

    {:ok, tokens} =
      OAuth.token(%{
        "grant_type" => "authorization_code",
        "code" => code,
        "client_id" => client.client_id,
        "redirect_uri" => @redirect_uri,
        "code_verifier" => verifier,
        "resource" => SideboardMCP.resource_url()
      })

    Map.put(tokens, :client, client)
  end
end
