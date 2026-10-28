defmodule Sideboard.Repo do
  use Ecto.Repo,
    otp_app: :sideboard,
    adapter: Ecto.Adapters.Postgres
end
