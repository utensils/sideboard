defmodule SideboardWeb.Router do
  use SideboardWeb, :router

  import SideboardWeb.UserAuth

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {SideboardWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
    plug :fetch_current_scope_for_user
  end

  pipeline :api do
    plug :accepts, ["json"]
  end

  scope "/", SideboardWeb do
    pipe_through :browser

    get "/", PageController, :home

    # Public, read-only share links: the token is the credential.
    live_session :shared, on_mount: [{SideboardWeb.UserAuth, :mount_current_scope}] do
      live "/s/:token", ShareLive.Show, :show
    end
  end

  # No session, CSRF or browser headers: MCP clients authenticate with bearer
  # tokens only.
  pipeline :mcp do
    plug SideboardWeb.Plugs.McpOriginCheck
    plug SideboardWeb.Plugs.McpBearerAuth
    plug SideboardWeb.Plugs.McpScopeCheck
  end

  scope "/mcp" do
    pipe_through :mcp
    forward "/", Anubis.Server.Transport.StreamableHTTP.Plug, server: SideboardMCP.Server
  end

  # OAuth discovery and token endpoints: no session or CSRF (clients are
  # public and send everything in the request), open CORS for browser clients.
  pipeline :oauth_api do
    plug SideboardWeb.Plugs.Cors
  end

  scope "/.well-known", SideboardWeb do
    pipe_through :oauth_api

    get "/oauth-protected-resource", OAuthMetadataController, :protected_resource
    get "/oauth-protected-resource/mcp", OAuthMetadataController, :protected_resource
    get "/oauth-authorization-server", OAuthMetadataController, :authorization_server
    options "/*path", OAuthMetadataController, :protected_resource
  end

  scope "/oauth", SideboardWeb do
    pipe_through :oauth_api

    post "/token", OAuthController, :token
    post "/revoke", OAuthController, :revoke
    post "/register", OAuthController, :register
    options "/*path", OAuthController, :token
  end

  # Enable LiveDashboard and Swoosh mailbox preview in development
  if Application.compile_env(:sideboard, :dev_routes) do
    # If you want to use the LiveDashboard in production, you should put
    # it behind authentication and allow only admins to access it.
    # If your application does not have an admins-only section yet,
    # you can use Plug.BasicAuth to set up some basic authentication
    # as long as you are also using SSL (which you should anyway).
    import Phoenix.LiveDashboard.Router

    scope "/dev" do
      pipe_through :browser

      live_dashboard "/dashboard", metrics: SideboardWeb.Telemetry
      forward "/mailbox", Plug.Swoosh.MailboxPreview
    end
  end

  ## Authentication routes

  scope "/", SideboardWeb do
    pipe_through [:browser, :require_authenticated_user]

    live_session :require_authenticated_user,
      on_mount: [{SideboardWeb.UserAuth, :require_authenticated}] do
      live "/users/settings", UserLive.Settings, :edit
      live "/users/settings/confirm-email/:token", UserLive.Settings, :confirm_email
    end

    post "/users/update-password", UserSessionController, :update_password

    get "/oauth/authorize", OAuthAuthorizeController, :show
    post "/oauth/authorize", OAuthAuthorizeController, :create
  end

  scope "/", SideboardWeb do
    pipe_through [:browser, :require_authenticated_user]

    live_session :authenticated_no_org,
      on_mount: [{SideboardWeb.UserAuth, :require_authenticated}] do
      live "/orgs/new", OrgLive.New, :new
      live "/invitations/:token", InvitationLive.Show, :show
    end

    live_session :org,
      on_mount: [
        {SideboardWeb.UserAuth, :require_authenticated},
        {SideboardWeb.OrgHooks, :assign_org}
      ] do
      live "/o/:org_slug", ArtifactLive.Index, :index
      live "/o/:org_slug/a/:slug", ArtifactLive.Show, :show
      live "/o/:org_slug/tokens", TokenLive.Index, :index
      live "/o/:org_slug/connections", ConnectionLive.Index, :index
    end

    live_session :org_admin,
      on_mount: [
        {SideboardWeb.UserAuth, :require_authenticated},
        {SideboardWeb.OrgHooks, :assign_org},
        {SideboardWeb.OrgHooks, :require_admin}
      ] do
      live "/o/:org_slug/settings", OrgLive.Settings, :general
      live "/o/:org_slug/settings/members", OrgLive.Settings, :members
      live "/o/:org_slug/settings/theme", ThemeLive.Edit, :edit
    end
  end

  scope "/auth", SideboardWeb do
    pipe_through :browser

    get "/:provider", AuthController, :request
    get "/:provider/callback", AuthController, :callback
  end

  scope "/", SideboardWeb do
    pipe_through [:browser]

    live_session :current_user,
      on_mount: [{SideboardWeb.UserAuth, :mount_current_scope}] do
      live "/users/register", UserLive.Registration, :new
      live "/users/log-in", UserLive.Login, :new
      live "/users/log-in/:token", UserLive.Confirmation, :new
    end

    post "/users/log-in", UserSessionController, :create
    delete "/users/log-out", UserSessionController, :delete
  end
end
