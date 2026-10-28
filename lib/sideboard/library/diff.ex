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
  A diff for display: a list of hunks, each a list of `{op, old_line_no,
  new_line_no, text}` rows (`op` is `:eq`, `:ins` or `:del`; the line number
  for the side a row isn't on is `nil`). Unchanged runs longer than twice
  `:context` (default 3) lines are cut down to that many lines either side of
  a change. Returns `{:too_large, stats}` past the exact-diff size limit.
  """
  def hunks(old, new, opts \\ []) do
    {old_lines, new_lines} = {split(old), split(new)}
    context = Keyword.get(opts, :context, 3)

    if length(old_lines) + length(new_lines) <= @max_exact_lines do
      old_lines
      |> List.myers_difference(new_lines)
      |> number_rows()
      |> group_hunks(context)
    else
      {:too_large, stats(old, new)}
    end
  end

  defp number_rows(edits) do
    {rows, _} = Enum.flat_map_reduce(edits, {1, 1}, &number_run/2)
    rows
  end

  defp number_run({op, lines}, {old_no, new_no}) do
    rows = lines |> Enum.with_index() |> Enum.map(&row(op, old_no, new_no, &1))
    count = length(lines)

    case op do
      :eq -> {rows, {old_no + count, new_no + count}}
      :del -> {rows, {old_no + count, new_no}}
      :ins -> {rows, {old_no, new_no + count}}
    end
  end

  defp row(:eq, old_no, new_no, {text, i}), do: {:eq, old_no + i, new_no + i, text}
  defp row(:del, old_no, _new_no, {text, i}), do: {:del, old_no + i, nil, text}
  defp row(:ins, _old_no, new_no, {text, i}), do: {:ins, nil, new_no + i, text}

  # Keeps rows within `context` of a change, splitting into hunks where the
  # gap between changes is wider than that.
  defp group_hunks(rows, context) do
    indexed = Enum.with_index(rows)

    keep =
      for {{op, _, _, _}, i} <- indexed,
          op != :eq,
          at <- (i - context)..(i + context)//1,
          into: MapSet.new(),
          do: at

    indexed
    |> Enum.chunk_by(fn {_row, i} -> MapSet.member?(keep, i) end)
    |> Enum.filter(fn [{_row, i} | _] -> MapSet.member?(keep, i) end)
    |> Enum.map(fn chunk -> Enum.map(chunk, &elem(&1, 0)) end)
  end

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
