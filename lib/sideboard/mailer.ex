defmodule Sideboard.Mailer do
  use Swoosh.Mailer, otp_app: :sideboard

  def sender, do: {"Sideboard", Application.fetch_env!(:sideboard, :mail_from)}
end
