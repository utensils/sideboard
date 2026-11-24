defmodule SideboardMCP.Reply do
  @moduledoc """
  Builds tool results. Every result carries `structuredContent` plus a short
  text mirror; failures set `isError` and an `error` code agents can branch on:

    * `not_found` - no such record in this workspace
    * `forbidden` - the member's role doesn't allow it
    * `insufficient_scope` - the token wasn't granted the needed scope
    * `invalid` - arguments failed validation (`errors` says which)
    * `version_conflict` - `base_version` is stale; re-read and retry
    * `metadata_conflict` - metadata has changed; re-read and retry
    * `edit_failed` - an `old_string` didn't match exactly once
  """

  alias Anubis.Server.Response
  alias Sideboard.Accounts.Scope
  alias Sideboard.Policy

  @doc """
  The caller's scope, set by `SideboardWeb.Plugs.McpBearerAuth`.
  """
  def scope(frame), do: frame.assigns.current_scope

  @doc """
  Runs `fun` with the scope if it may perform `action`, else replies with a
  permission error. Every tool goes through this first.
  """
  def authorized(frame, action, fun) do
    scope = scope(frame)

    case Policy.authorize(scope, action) do
      :ok -> fun.(scope)
      {:error, reason} -> error(frame, reason, action)
    end
  end

  @doc """
  A successful result. `text` defaults to the JSON of `data`.
  """
  def ok(frame, data, text \\ nil) when is_map(data) do
    response =
      Response.tool()
      |> Response.text(text || Jason.encode!(data))
      |> Map.put(:structured_content, data)

    {:reply, response, frame}
  end

  @doc """
  A failed result from a context error.
  """
  def error(frame, reason, context \\ nil)

  def error(frame, :not_found, what),
    do: fail(frame, "not_found", "No #{what || "such record"} with that id in this workspace.")

  def error(frame, :forbidden, action) do
    role = scope(frame).role
    fail(frame, "forbidden", "Your role in this workspace (#{role}) can't #{verb(action)}.")
  end

  def error(frame, :insufficient_scope, action) do
    required = Policy.required_scope(action)

    fail(frame, "insufficient_scope", "This token wasn't granted the `#{required}` scope.", %{
      required_scope: required
    })
  end

  def error(frame, %Ecto.Changeset{} = changeset, _context) do
    fail(frame, "invalid", "Some arguments are invalid.", %{errors: errors_on(changeset)})
  end

  def error(frame, :folder_not_found, _context),
    do: fail(frame, "not_found", "No folder with that id in this workspace.")

  @doc """
  Replies to the outcome of a content or metadata write.
  """
  def write_result(frame, {:ok, artifact}, _artifact_id) do
    scope = scope(frame)
    Sideboard.AgentPresence.touch(scope, artifact.id, :editing)
    artifact = Sideboard.Repo.preload(artifact, :tags)

    ok(frame, %{
      artifact: SideboardMCP.Present.artifact(artifact, scope),
      message:
        "Saved. The artifact is at version #{artifact.current_version_number}; " <>
          "use base_version #{artifact.current_version_number} for your next change. " <>
          "For metadata edits, also pass base_metadata_revision #{artifact.metadata_revision}."
    })
  end

  def write_result(frame, {:error, {:conflict, details}}, artifact_id) do
    scope = scope(frame)
    %{base_version: base, current_version: current} = details

    diff =
      case Sideboard.Library.diff_summary(scope, artifact_id, base, current) do
        {:ok, summary} -> summary
        _ -> nil
      end

    fail(
      frame,
      "version_conflict",
      "The artifact moved on from version #{base} to #{current}; nothing was saved.",
      %{
        base_version: base,
        current_version: current,
        changes_since: Enum.map(details.changes_since, &SideboardMCP.Present.version/1),
        diff_summary: diff,
        hint:
          "Call get_artifact to read version #{current}, check whether your change still " <>
            "applies, then retry with base_version #{current}."
      }
    )
  end

  def write_result(frame, {:error, {:metadata_conflict, details}}, _artifact_id) do
    fail(
      frame,
      "metadata_conflict",
      "Artifact metadata has changed to revision #{details.current_metadata_revision}.",
      Map.put(
        details,
        :hint,
        "Call get_artifact, review the current metadata, and retry with its metadata_revision as base_metadata_revision."
      )
    )
  end

  def write_result(frame, {:error, {:edit_failed, %{index: index, matches: matches}}}, _id) do
    problem =
      if matches == 0,
        do: "was not found (or was empty)",
        else: "matched #{matches} times; it must match exactly once"

    fail(frame, "edit_failed", "Edit #{index}: old_string #{problem}. Nothing was saved.", %{
      index: index,
      matches: matches,
      hint:
        "Copy old_string exactly from get_artifact's html, including whitespace, and add " <>
          "surrounding text until it is unique. Edits apply in order."
    })
  end

  def write_result(frame, {:error, :version_not_found}, _id),
    do: fail(frame, "not_found", "That version number doesn't exist for this artifact.")

  def write_result(frame, {:error, reason}, _id), do: error(frame, reason, "artifact")

  @doc """
  A failed result with an explicit code and message.
  """
  def fail(frame, code, message, details \\ %{}) do
    data = Map.merge(%{error: code, message: message}, details)

    response =
      Response.tool()
      |> Response.text(Jason.encode!(data))
      |> Map.put(:structured_content, data)
      |> Map.put(:isError, true)

    {:reply, response, frame}
  end

  defp verb(:read), do: "read artifacts"
  defp verb(:write), do: "change artifacts"
  defp verb(:comment), do: "comment"
  defp verb(_), do: "do that"

  defp errors_on(changeset) do
    Ecto.Changeset.traverse_errors(changeset, fn {message, opts} ->
      Regex.replace(~r"%{(\w+)}", message, fn _, key ->
        opts |> Keyword.get(String.to_existing_atom(key), key) |> to_string()
      end)
    end)
  end

  @doc false
  def org_id(frame), do: Scope.org_id(scope(frame))
end
