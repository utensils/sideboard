defmodule Sideboard.Library.HTML do
  @moduledoc """
  Reads artifact HTML on the server. Nothing here rewrites what is stored;
  artifacts are kept exactly as their author wrote them.
  """

  @invisible ~w(script style template noscript head svg)

  @doc """
  The visible text of a document, whitespace-collapsed, for search and
  summaries.
  """
  def text_content(html) when is_binary(html) do
    case Floki.parse_document(html) do
      {:ok, tree} ->
        tree
        |> Floki.filter_out(Enum.join(@invisible, ", "))
        |> Floki.text(sep: " ")
        |> String.replace(~r/\s+/u, " ")
        |> String.trim()

      {:error, _} ->
        ""
    end
  end

  @doc """
  The document's `<title>`, if it has one.
  """
  def title(html) when is_binary(html) do
    with {:ok, tree} <- Floki.parse_document(html),
         [_ | _] = nodes <- Floki.find(tree, "title"),
         text when text != "" <- nodes |> Floki.text() |> String.trim() do
      text
    else
      _ -> nil
    end
  end
end
