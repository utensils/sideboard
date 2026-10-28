defmodule Sideboard.Tenancy do
  @moduledoc """
  Assertions that prove one organization can never reach another's data.

  Pass a scope from org B and a function that tries to act on a record owned
  by org A. The call must fail with `:not_found` or `:forbidden`, return an
  empty result, or raise `Ecto.NoResultsError`; anything else fails the test.
  """

  import ExUnit.Assertions

  def assert_cross_org_denied(fun) when is_function(fun, 0) do
    result =
      try do
        fun.()
      rescue
        Ecto.NoResultsError -> {:error, :not_found}
      end

    assert denied?(result), "expected cross-org access to be denied, got: #{inspect(result)}"
  end

  defp denied?({:error, reason}) when reason in [:not_found, :forbidden], do: true
  defp denied?(nil), do: true
  defp denied?([]), do: true
  defp denied?(_), do: false
end
