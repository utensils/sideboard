defmodule Sideboard.Mailer.Unconfigured do
  @moduledoc "Reports unavailable email delivery on installations without provider credentials."
  use Swoosh.Adapter

  @impl true
  def deliver(_email, _config), do: {:error, :mailer_unconfigured}
end
