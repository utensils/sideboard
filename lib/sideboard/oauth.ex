defmodule Sideboard.OAuth do
  @moduledoc """
  The OAuth 2.1 authorization server MCP clients use to act for a person in
  one organization.

  - Clients identify themselves with a Client ID Metadata Document URL
    (preferred) or register at `/oauth/register` (DCR, deprecated). All are
    public clients: PKCE S256 is required and no secrets exist.
  - Every authorization request and code exchange names the MCP server as its
    `resource` (RFC 8707), and tokens are only accepted there.
  - Access tokens last an hour; refresh tokens rotate on every use, and reusing
    one revokes everything issued from the same authorization.
  - Like personal API tokens, an OAuth token's permissions are its scopes
    intersected with the user's *current* role.
  """

  import Ecto.Query, warn: false

  alias Ecto.Multi
  alias Sideboard.Accounts.{Scope, User}
  alias Sideboard.Agents.Agent
  alias Sideboard.OAuth.{AuthorizationCode, CIMD, Client, Grant, PKCE, RedirectURI, Token}
  alias Sideboard.{Orgs, Policy, Repo}

  @code_ttl 60
  @access_ttl 60 * 60
  @refresh_ttl 30 * 24 * 60 * 60
  @touch_interval 60

  @doc """
  The issuer identifier: the app's origin, with no path.
  """
  def issuer, do: SideboardWeb.Endpoint.url()

  def access_token_ttl, do: @access_ttl

  ## Clients

  @doc """
  Looks up the client for `client_id`. URL client ids are metadata documents,
  served from cache or fetched; anything else must be a registered DCR client.
  """
  @spec resolve_client(term()) :: {:ok, Client.t()} | {:error, atom()}
  def resolve_client(client_id) when is_binary(client_id) do
    if CIMD.client_id_url?(client_id),
      do: resolve_cimd_client(client_id),
      else: resolve_dcr_client(client_id)
  end

  def resolve_client(_client_id), do: {:error, :invalid_client}

  defp resolve_cimd_client(url) do
    now = DateTime.utc_now(:second)

    case Repo.get_by(Client, client_id: url, kind: :cimd) do
      %Client{expires_at: expires_at} = client when not is_nil(expires_at) ->
        if DateTime.after?(expires_at, now),
          do: {:ok, client},
          else: refresh_cimd_client(url, now)

      _ ->
        refresh_cimd_client(url, now)
    end
  end

  # Failed fetches are never cached: the next request tries again.
  defp refresh_cimd_client(url, now) do
    with {:ok, attrs, ttl} <- CIMD.fetch(url) do
      attrs =
        Map.merge(attrs, %{
          client_id: url,
          kind: :cimd,
          fetched_at: now,
          expires_at: DateTime.add(now, ttl),
          inserted_at: now,
          updated_at: now
        })

      Repo.insert(struct(Client, attrs),
        on_conflict:
          {:replace,
           [
             :client_name,
             :client_uri,
             :redirect_uris,
             :metadata,
             :fetched_at,
             :expires_at,
             :updated_at
           ]},
        conflict_target: :client_id,
        returning: true
      )
    end
  end

  defp resolve_dcr_client(client_id) do
    case Repo.get_by(Client, client_id: client_id, kind: :dcr) do
      nil -> {:error, :invalid_client}
      client -> {:ok, client}
    end
  end

  @doc """
  Dynamic Client Registration (RFC 7591), kept for clients that don't support
  metadata documents. Only public clients are registered.

  Returns `{:ok, client}` or `{:error, error_code, description}`.
  """
  def register_client(params) when is_map(params) do
    grant_types = params["grant_types"] || ["authorization_code", "refresh_token"]
    response_types = params["response_types"] || ["code"]

    with :ok <- check_dcr_redirect_uris(params["redirect_uris"]),
         :ok <- check_dcr_auth_method(params["token_endpoint_auth_method"]),
         :ok <- check_dcr_grant_types(grant_types),
         :ok <- check_dcr_response_types(response_types) do
      %Client{
        client_id: "sb_dcr_" <> Base.url_encode64(:crypto.strong_rand_bytes(16), padding: false),
        kind: :dcr,
        client_name: dcr_client_name(params["client_name"]),
        redirect_uris: params["redirect_uris"],
        metadata: %{
          "grant_types" => grant_types,
          "response_types" => response_types,
          "application_type" => params["application_type"]
        }
      }
      |> Repo.insert()
      |> case do
        {:ok, client} -> {:ok, client}
        {:error, _changeset} -> {:error, "invalid_client_metadata", "could not register client"}
      end
    end
  end

  defp check_dcr_redirect_uris([_ | _] = uris) do
    if Enum.all?(uris, &RedirectURI.valid?/1), do: :ok, else: check_dcr_redirect_uris(nil)
  end

  defp check_dcr_redirect_uris(_uris),
    do: {:error, "invalid_redirect_uri", "redirect_uris must be HTTPS or loopback HTTP URLs"}

  defp check_dcr_auth_method(method) when method in [nil, "none"], do: :ok

  defp check_dcr_auth_method(_method),
    do: {:error, "invalid_client_metadata", "only public clients are supported; use \"none\""}

  defp check_dcr_grant_types(types) when is_list(types) do
    if "authorization_code" in types and types -- ["authorization_code", "refresh_token"] == [],
      do: :ok,
      else: check_dcr_grant_types(nil)
  end

  defp check_dcr_grant_types(_types),
    do: {:error, "invalid_client_metadata", "unsupported grant_types"}

  defp check_dcr_response_types(["code"]), do: :ok

  defp check_dcr_response_types(_types),
    do: {:error, "invalid_client_metadata", "response_types must be [\"code\"]"}

  defp dcr_client_name(name) when is_binary(name) and name != "",
    do: name |> String.trim() |> String.slice(0, 100)

  defp dcr_client_name(_name), do: "Unnamed client"

  ## Authorization requests

  @doc """
  Validates `/oauth/authorize` parameters.

  - `{:ok, request}` when the request can be shown to the user;
  - `{:error, :client, reason}` when the client or redirect URI can't be
    trusted, so the error must be shown here and never redirected;
  - `{:error, :redirect, redirect_uri, error, description}` for other errors,
    which go back to the client.
  """
  def validate_authorization_request(params) do
    with {:ok, client} <- resolve_client(params["client_id"]) |> client_error(),
         {:ok, redirect_uri} <- check_redirect_uri(client, params["redirect_uri"]) do
      case validate_request_params(params) do
        {:ok, scopes} ->
          {:ok,
           %{
             client: client,
             redirect_uri: redirect_uri,
             state: params["state"],
             code_challenge: params["code_challenge"],
             scopes: scopes,
             resource: canonical_resource()
           }}

        {:error, error, description} ->
          {:error, :redirect, redirect_uri, error, description}
      end
    end
  end

  defp validate_request_params(params) do
    cond do
      params["response_type"] != "code" ->
        {:error, "unsupported_response_type", "response_type must be code"}

      not PKCE.valid_challenge?(params["code_challenge"]) ->
        {:error, "invalid_request", "a PKCE code_challenge is required"}

      not (is_nil(params["state"]) or is_binary(params["state"])) ->
        {:error, "invalid_request", "state must be a string"}

      params["code_challenge_method"] != "S256" ->
        {:error, "invalid_request", "code_challenge_method must be S256"}

      not resource_matches?(params["resource"]) ->
        invalid_target()

      true ->
        parse_scopes(params["scope"])
    end
  end

  defp client_error({:ok, client}), do: {:ok, client}
  defp client_error({:error, reason}), do: {:error, :client, reason}

  defp check_redirect_uri(client, uri) do
    if RedirectURI.allowed?(client.redirect_uris, uri),
      do: {:ok, uri},
      else: {:error, :client, :invalid_redirect_uri}
  end

  # No scope means everything the client could ask for; the user can narrow
  # it on the consent screen. Scopes we don't know are ignored.
  defp parse_scopes(nil), do: {:ok, Policy.oauth_scopes()}

  defp parse_scopes(scope) when is_binary(scope) do
    requested = String.split(scope, " ", trim: true)

    case Enum.filter(Policy.oauth_scopes(), &(&1 in requested)) do
      [] -> {:error, "invalid_scope", "request one of: #{Enum.join(Policy.oauth_scopes(), " ")}"}
      scopes -> {:ok, scopes}
    end
  end

  defp parse_scopes(_scope), do: {:error, "invalid_scope", "scope must be a string"}

  @doc """
  The MCP server's canonical resource URI, which tokens are bound to.
  """
  def canonical_resource, do: normalize_resource(SideboardMCP.resource_url())

  @doc """
  True if `resource` names this MCP server. Scheme and host compare
  case-insensitively and a trailing slash is ignored; fragments are invalid.
  """
  def resource_matches?(resource) when is_binary(resource),
    do: normalize_resource(resource) == canonical_resource()

  def resource_matches?(_resource), do: false

  defp normalize_resource(resource) do
    case URI.new(resource) do
      {:ok, %URI{scheme: scheme, host: host, fragment: nil} = uri}
      when is_binary(scheme) and is_binary(host) ->
        path = if uri.path in [nil, "/"], do: nil, else: String.trim_trailing(uri.path, "/")

        URI.to_string(%{
          uri
          | scheme: String.downcase(scheme),
            host: String.downcase(host),
            path: path
        })

      _ ->
        :invalid
    end
  end

  @doc """
  Records the user's consent: issues a 60-second authorization code for the
  approved subset of the requested scopes, bound to `org_id`.
  """
  def authorize(%User{} = user, org_id, request, approved_scopes) do
    scopes = Enum.filter(request.scopes, &(&1 in List.wrap(approved_scopes)))

    cond do
      Orgs.get_user_org(user, org_id) == nil ->
        {:error, :not_member}

      scopes == [] ->
        {:error, :no_scopes}

      true ->
        raw = "sb_ac_" <> Base.url_encode64(:crypto.strong_rand_bytes(32), padding: false)

        Repo.insert!(%AuthorizationCode{
          code_hash: Token.hash(raw),
          org_id: org_id,
          user_id: user.id,
          client_id: request.client.id,
          redirect_uri: request.redirect_uri,
          code_challenge: request.code_challenge,
          scopes: scopes,
          resource: request.resource,
          expires_at: DateTime.add(DateTime.utc_now(:second), @code_ttl)
        })

        {:ok, raw}
    end
  end

  ## Token endpoint

  @doc """
  Handles a token request. Returns `{:ok, response}` with the JSON body or
  `{:error, error_code, description}`.
  """
  def token(%{"grant_type" => "authorization_code"} = params), do: exchange_code(params)
  def token(%{"grant_type" => "refresh_token"} = params), do: refresh(params)

  def token(%{"grant_type" => _}),
    do: {:error, "unsupported_grant_type", "use authorization_code or refresh_token"}

  def token(_params), do: {:error, "invalid_request", "grant_type is required"}

  defp exchange_code(params) do
    now = DateTime.utc_now(:second)

    Repo.transaction(fn ->
      with {:ok, code} <- lock_code(params["code"]),
           :ok <- check_unused(code, "authorization code already used", now),
           :ok <- check_code_request(code, params, now) do
        issue_for_code(code, now)
      end
    end)
    |> unwrap_transaction()
  end

  defp lock_code(raw) when is_binary(raw) do
    query =
      from c in AuthorizationCode,
        where: c.code_hash == ^Token.hash(raw),
        lock: "FOR UPDATE",
        preload: :client

    case Repo.one(query) do
      nil -> invalid_grant("unknown authorization code")
      code -> {:ok, code}
    end
  end

  defp lock_code(_raw), do: invalid_grant("unknown authorization code")

  # A replayed code or refresh token may be stolen, so revoke everything issued
  # from the same authorization.
  defp check_unused(%{used_at: nil}, _description, _now), do: :ok

  defp check_unused(%{family_id: family_id}, description, now) do
    revoke_family(family_id, now)
    invalid_grant(description)
  end

  defp check_code_request(code, params, now) do
    cond do
      DateTime.before?(code.expires_at, now) ->
        invalid_grant("authorization code expired")

      params["client_id"] != code.client.client_id ->
        invalid_grant("code was issued to another client")

      params["redirect_uri"] != code.redirect_uri ->
        invalid_grant("redirect_uri does not match the authorization request")

      not PKCE.verify?(params["code_verifier"], code.code_challenge) ->
        invalid_grant("code_verifier does not match code_challenge")

      not resource_matches?(params["resource"]) ->
        invalid_target()

      true ->
        :ok
    end
  end

  defp issue_for_code(code, now) do
    user = Repo.get!(User, code.user_id)

    case Orgs.get_user_org(user, code.org_id) do
      nil ->
        invalid_grant("you are no longer a member of this workspace")

      _membership ->
        family_id = Ecto.UUID.generate()
        Repo.update!(Ecto.Changeset.change(code, used_at: now, family_id: family_id))

        agent = upsert_agent(code, now)

        grant =
          Repo.insert!(
            %Grant{
              org_id: code.org_id,
              user_id: code.user_id,
              client_id: code.client_id,
              agent_id: agent.id,
              scopes: code.scopes
            },
            on_conflict: [
              set: [scopes: code.scopes, agent_id: agent.id, revoked_at: nil, updated_at: now]
            ],
            conflict_target: [:org_id, :user_id, :client_id],
            returning: true
          )

        issue_pair(grant, family_id, code.scopes, code.resource, now)
    end
  end

  # One agent per person, org and client, named after the client, so
  # re-authorizing keeps the same identity in history.
  defp upsert_agent(code, now) do
    Repo.insert!(
      %Agent{
        org_id: code.org_id,
        user_id: code.user_id,
        oauth_client_id: code.client_id,
        name: code.client.client_name,
        kind: :oauth_client
      },
      on_conflict: [set: [name: code.client.client_name, updated_at: now]],
      conflict_target:
        {:unsafe_fragment, "(org_id, user_id, oauth_client_id) WHERE oauth_client_id IS NOT NULL"},
      returning: true
    )
  end

  defp refresh(params) do
    now = DateTime.utc_now(:second)

    Repo.transaction(fn ->
      with {:ok, token} <- lock_refresh_token(params["refresh_token"]),
           :ok <- check_client(token, params["client_id"]),
           :ok <- check_unused(token, "refresh token already used", now),
           :ok <- check_refresh_request(token, params, now) do
        refresh_token(token, params["scope"], now)
      end
    end)
    |> unwrap_transaction()
  end

  defp lock_refresh_token(raw) when is_binary(raw) do
    query =
      from t in Token,
        where: t.token_hash == ^Token.hash(raw) and t.kind == :refresh,
        lock: "FOR UPDATE",
        preload: [grant: :client]

    case Repo.one(query) do
      nil -> invalid_grant("unknown refresh token")
      token -> {:ok, token}
    end
  end

  defp lock_refresh_token(_raw), do: invalid_grant("unknown refresh token")

  defp check_client(token, client_id) do
    if token.grant.client.client_id == client_id,
      do: :ok,
      else: invalid_grant("refresh token was issued to another client")
  end

  # Refresh requests may omit `resource`; the token keeps the one it was
  # issued for.
  defp check_refresh_request(token, params, now) do
    cond do
      token.revoked_at != nil or token.grant.revoked_at != nil ->
        invalid_grant("refresh token is no longer valid")

      DateTime.before?(token.expires_at, now) ->
        invalid_grant("refresh token is no longer valid")

      params["resource"] != nil and not resource_matches?(params["resource"]) ->
        invalid_target()

      true ->
        :ok
    end
  end

  defp refresh_token(token, scope_param, now) do
    scopes =
      if is_binary(scope_param),
        do: String.split(scope_param, " ", trim: true),
        else: token.scopes

    user = Repo.get!(User, token.grant.user_id)

    cond do
      scopes == [] or scopes -- token.scopes != [] ->
        {:error, "invalid_scope", "scope must be a subset of the original grant"}

      Orgs.get_user_org(user, token.grant.org_id) == nil ->
        invalid_grant("you are no longer a member of this workspace")

      true ->
        Repo.update!(Ecto.Changeset.change(token, used_at: now))
        issue_pair(token.grant, token.family_id, scopes, token.resource, now)
    end
  end

  defp issue_pair(grant, family_id, scopes, resource, now) do
    {access, access_hash} = Token.generate(:access)
    {refresh, refresh_hash} = Token.generate(:refresh)

    base = %{
      grant_id: grant.id,
      family_id: family_id,
      scopes: scopes,
      resource: resource,
      inserted_at: now
    }

    Repo.insert_all(Token, [
      Map.merge(base, %{
        kind: :access,
        token_hash: access_hash,
        expires_at: DateTime.add(now, @access_ttl)
      }),
      Map.merge(base, %{
        kind: :refresh,
        token_hash: refresh_hash,
        expires_at: DateTime.add(now, @refresh_ttl)
      })
    ])

    {:ok,
     %{
       access_token: access,
       token_type: "Bearer",
       expires_in: @access_ttl,
       refresh_token: refresh,
       scope: Enum.join(scopes, " ")
     }}
  end

  defp invalid_grant(description), do: {:error, "invalid_grant", description}

  defp invalid_target, do: {:error, "invalid_target", "resource must be #{canonical_resource()}"}

  # Errors are returned (not rolled back) so revocations made while rejecting a
  # replayed code or refresh token are kept.
  defp unwrap_transaction({:ok, result}), do: result

  defp revoke_family(nil, _now), do: :ok

  defp revoke_family(family_id, now) do
    Repo.update_all(
      from(t in Token, where: t.family_id == ^family_id and is_nil(t.revoked_at)),
      set: [revoked_at: now]
    )

    :ok
  end

  @doc """
  Token revocation (RFC 7009). Revoking a refresh token also revokes the access
  tokens from the same authorization. Unknown tokens, and tokens belonging to
  another client, are silently ignored, as the RFC requires.
  """
  def revoke(%{"token" => raw} = params) when is_binary(raw) do
    now = DateTime.utc_now(:second)

    token =
      Repo.one(
        from t in Token, where: t.token_hash == ^Token.hash(raw), preload: [grant: :client]
      )

    cond do
      token == nil or token.grant.client.client_id != params["client_id"] ->
        :ok

      token.kind == :refresh ->
        revoke_family(token.family_id, now)

      true ->
        Repo.update_all(from(t in Token, where: t.id == ^token.id), set: [revoked_at: now])
        :ok
    end
  end

  def revoke(_params), do: {:error, "invalid_request", "token is required"}

  ## Resource server

  @doc """
  Resolves an access token presented to the MCP server, or
  `{:error, :invalid}` if it is unknown, expired, revoked, issued for another
  resource, or its user has left the org.
  """
  def authenticate_access_token(raw) when is_binary(raw) do
    now = DateTime.utc_now(:second)

    with true <- String.starts_with?(raw, Token.prefix(:access)),
         %Token{} = token <-
           Repo.one(
             from t in Token,
               join: g in assoc(t, :grant),
               where: t.token_hash == ^Token.hash(raw) and t.kind == :access,
               where: is_nil(t.revoked_at) and t.expires_at > ^now and is_nil(g.revoked_at),
               preload: [grant: {g, agent: :user}]
           ),
         true <- resource_matches?(token.resource),
         {org, role} <- Orgs.get_user_org(token.grant.agent.user, token.grant.org_id) do
      touch(token.grant, now)

      scope =
        token.grant.agent.user
        |> Scope.for_user()
        |> Scope.put_org(org, role)
        |> Scope.put_agent(token.grant.agent, token.scopes)

      {:ok, scope}
    else
      _ -> {:error, :invalid}
    end
  end

  defp touch(grant, now) do
    if stale?(grant.last_used_at, now) do
      Repo.update_all(from(g in Grant, where: g.id == ^grant.id), set: [last_used_at: now])
    end

    if stale?(grant.agent.last_seen_at, now) do
      Repo.update_all(from(a in Agent, where: a.id == ^grant.agent_id), set: [last_seen_at: now])
    end
  end

  defp stale?(nil, _now), do: true
  defp stale?(at, now), do: DateTime.diff(now, at) >= @touch_interval

  ## Connected agents

  @doc """
  The scope user's active grants in the scope's org, newest first.
  """
  def list_grants(%Scope{user: %User{id: user_id}} = scope) do
    from(g in Grant,
      where: g.org_id == ^Scope.org_id(scope) and g.user_id == ^user_id and is_nil(g.revoked_at),
      order_by: [desc: g.updated_at, desc: g.id],
      preload: [:client, agent: :user]
    )
    |> Repo.all()
  end

  @doc """
  Disconnects an agent: revokes the grant and every token issued under it.
  """
  def revoke_grant(%Scope{user: %User{id: user_id}} = scope, id) do
    now = DateTime.utc_now(:second)

    case Repo.get_by(Grant, id: id, org_id: Scope.org_id(scope), user_id: user_id) do
      nil ->
        {:error, :not_found}

      grant ->
        Multi.new()
        |> Multi.update(:grant, Ecto.Changeset.change(grant, revoked_at: now))
        |> Multi.update_all(
          :tokens,
          from(t in Token, where: t.grant_id == ^grant.id and is_nil(t.revoked_at)),
          set: [revoked_at: now]
        )
        |> Repo.transaction()
        |> case do
          {:ok, %{grant: grant}} -> {:ok, grant}
          {:error, _step, reason, _} -> {:error, reason}
        end
    end
  end
end
