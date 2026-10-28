defmodule SideboardWeb.Plugs.Health do
  @moduledoc """
  `GET /healthz` for the load balancer: 200 when the database answers, 503
  otherwise. Answered before the session, logger and router run, and
  excluded from `force_ssl` because Fly's checks come over plain HTTP.
  """
  @behaviour Plug

  import Plug.Conn

  @impl true
  def init(opts), do: opts

  @impl true
  def call(%Plug.Conn{method: method, path_info: ["healthz"]} = conn, _opts)
      when method in ["GET", "HEAD"] do
    {status, body} =
      try do
        Sideboard.Repo.query!("SELECT 1", [], timeout: 2_000)
        {200, "ok"}
      rescue
        _ -> {503, "database unavailable"}
      end

    conn
    |> put_resp_content_type("text/plain")
    |> put_resp_header("cache-control", "no-store")
    |> send_resp(status, body)
    |> halt()
  end

  def call(conn, _opts), do: conn
end
