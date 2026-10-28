defmodule SideboardWeb.OAuthAuthorizeController do
  @moduledoc """
  The OAuth authorization endpoint: shows the consent screen (GET) and records
  the user's decision (POST).

  Untrusted clients and redirect URIs are reported on our own page and never
  redirected to. The POST validates the whole request again from its params
  (the client comes from cache), so nothing in the form is trusted.
  """
  use SideboardWeb, :controller

  alias Sideboard.{OAuth, Orgs}
  alias Sideboard.OAuth.{Client, RedirectURI}

  # Parameters carried through the consent form.
  @passthrough ~w(response_type client_id redirect_uri state scope code_challenge code_challenge_method resource)

  def show(conn, params) do
    with {:ok, request} <- validate(conn, params) do
      user = conn.assigns.current_scope.user
      orgs = Orgs.list_user_orgs(user)

      render(conn, :consent,
        page_title: "Connect #{request.client.client_name}",
        request: request,
        client: request.client,
        verified_host: Client.verified_host(request.client),
        redirect_host: URI.parse(request.redirect_uri).host,
        loopback: RedirectURI.loopback_uri?(request.redirect_uri),
        orgs: orgs,
        selected_org_id: user.last_org_id || (orgs |> List.first() |> elem(0)).id,
        oauth_params: Map.take(params, @passthrough)
      )
    end
  end

  def create(conn, params) do
    with {:ok, request} <- validate(conn, params) do
      if params["decision"] == "allow" do
        allow(conn, request, params)
      else
        redirect_back(conn, request,
          error: "access_denied",
          error_description: "The user denied access"
        )
      end
    end
  end

  defp allow(conn, request, params) do
    user = conn.assigns.current_scope.user

    with {org_id, ""} <- Integer.parse(params["org_id"] || ""),
         {:ok, code} <- OAuth.authorize(user, org_id, request, params["approved_scopes"] || []) do
      redirect_back(conn, request, code: code)
    else
      {:error, :no_scopes} ->
        redirect_back(conn, request,
          error: "access_denied",
          error_description: "No permissions were granted"
        )

      _ ->
        conn
        |> put_status(403)
        |> render(:error,
          page_title: "Can't connect",
          message: "You're not a member of that workspace."
        )
    end
  end

  defp validate(conn, params) do
    case OAuth.validate_authorization_request(params) do
      {:ok, request} ->
        {:ok, request}

      {:error, :client, reason} ->
        conn
        |> put_status(400)
        |> render(:error, page_title: "Can't connect", message: client_error_message(reason))

      {:error, :redirect, redirect_uri, error, description} ->
        state = if is_binary(params["state"]), do: params["state"]

        redirect_back(conn, %{redirect_uri: redirect_uri, state: state},
          error: error,
          error_description: description
        )
    end
  end

  # Every response carries `iss` (RFC 9207), errors included, so clients can
  # detect mix-up attacks.
  defp redirect_back(conn, %{redirect_uri: redirect_uri, state: state}, query) do
    query = query ++ [state: state, iss: OAuth.issuer()]
    query = Enum.reject(query, fn {_k, v} -> is_nil(v) end)

    url =
      redirect_uri
      |> URI.parse()
      |> URI.append_query(URI.encode_query(query))
      |> URI.to_string()

    redirect(conn, external: url)
  end

  defp client_error_message(:invalid_redirect_uri),
    do:
      "The app asked to send you to an address it hasn't registered, so Sideboard won't send you there."

  defp client_error_message(:private_address),
    do: "The app's client ID points to a private network address, which Sideboard won't fetch."

  defp client_error_message(:client_id_mismatch),
    do: "The app's metadata document doesn't match its client ID."

  defp client_error_message(:unsupported_auth_method),
    do: "The app wants to authenticate with a client secret, which Sideboard doesn't support."

  defp client_error_message(reason)
       when reason in [:fetch_failed, :unresolvable, :too_large, :invalid_metadata],
       do: "Sideboard couldn't load a valid metadata document for this app."

  defp client_error_message(_reason),
    do: "This app isn't registered with Sideboard, or its client ID is invalid."
end
