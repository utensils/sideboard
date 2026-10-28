defmodule Sideboard.OAuth.PKCE do
  @moduledoc """
  PKCE with the S256 method only (RFC 7636).
  """

  # 43–128 characters from the unreserved set; a base64url SHA-256 is 43.
  @pattern ~r/\A[A-Za-z0-9\-._~]{43,128}\z/

  def valid_challenge?(challenge), do: is_binary(challenge) and challenge =~ @pattern

  def verify?(verifier, challenge) when is_binary(verifier) and is_binary(challenge) do
    verifier =~ @pattern and
      Plug.Crypto.secure_compare(
        Base.url_encode64(:crypto.hash(:sha256, verifier), padding: false),
        challenge
      )
  end

  def verify?(_verifier, _challenge), do: false
end
