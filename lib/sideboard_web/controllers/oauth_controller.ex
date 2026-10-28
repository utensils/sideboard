defmodule SideboardWeb.OAuthController do
  @moduledoc """
  The OAuth token, revocation and dynamic registration endpoints. They take no
  cookies; clients are public and identify themselves by `client_id`.
  """
  use SideboardWeb, :controller

  alias Sideboard.OAuth

  def token(conn, params) do
    conn = no_store(conn)

    case OAuth.token(params) do
      {:ok, response} -> json(conn, response)
      {:error, error, description} -> oauth_error(conn, 400, error, description)
    end
  end

  def revoke(conn, params) do
    case OAuth.revoke(params) do
      :ok -> send_resp(conn, 200, "")
      {:error, error, description} -> oauth_error(conn, 400, error, description)
    end
  end

  def register(conn, params) do
    case OAuth.register_client(params) do
      {:ok, client} ->
        conn
        |> no_store()
        |> put_status(201)
        |> json(%{
          client_id: client.client_id,
          client_id_issued_at: DateTime.to_unix(client.inserted_at),
          client_name: client.client_name,
          redirect_uris: client.redirect_uris,
          grant_types: client.metadata["grant_types"],
          response_types: client.metadata["response_types"],
          token_endpoint_auth_method: "none"
        })

      {:error, error, description} ->
        oauth_error(conn, 400, error, description)
    end
  end

  defp no_store(conn) do
    conn
    |> put_resp_header("cache-control", "no-store")
    |> put_resp_header("pragma", "no-cache")
  end

  defp oauth_error(conn, status, error, description) do
    conn
    |> put_status(status)
    |> json(%{error: error, error_description: description})
  end
end
