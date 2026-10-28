defmodule Sideboard.Library.Diff do
  @moduledoc """
  Line diffs between artifact versions.
  """

  # Myers is O(N·D); past this size, count changed lines as multisets instead,
  # which ignores moves but stays linear.
  @max_exact_lines 5_000

  @doc """
  The line diff of two documents, as from `List.myers_difference/2`.
  """
  def lines(old, new), do: List.myers_difference(split(old), split(new))

  @doc """
  How many lines were added and removed going from `old` to `new`.
  """
  def stats(old, new) do
    {old_lines, new_lines} = {split(old), split(new)}

    if length(old_lines) + length(new_lines) <= @max_exact_lines do
      old_lines
      |> List.myers_difference(new_lines)
      |> Enum.reduce(%{added: 0, removed: 0}, fn
        {:ins, lines}, acc -> %{acc | added: acc.added + length(lines)}
        {:del, lines}, acc -> %{acc | removed: acc.removed + length(lines)}
        {:eq, _}, acc -> acc
      end)
    else
      {old_counts, new_counts} = {Enum.frequencies(old_lines), Enum.frequencies(new_lines)}
      %{added: surplus(new_counts, old_counts), removed: surplus(old_counts, new_counts)}
    end
  end

  @doc """
  A short summary such as "+3 −1 lines".
  """
  def summary(old, new) do
    %{added: added, removed: removed} = stats(old, new)
    "+#{added} −#{removed} lines"
  end

  defp surplus(counts, other) do
    Enum.reduce(counts, 0, fn {line, n}, acc -> acc + max(n - Map.get(other, line, 0), 0) end)
  end

  defp split(text), do: String.split(text || "", ["\r\n", "\n"])
end
