defmodule Sideboard.Discussions do
  @moduledoc """
  Comment threads on artifacts.

  Reading needs `:read`; writing, replying and resolving need `:comment`
  (viewers can comment). Comments don't take a `base_version`: they never
  change the artifact, and anchors record the version they were written on.
  """

  import Ecto.Query, warn: false

  alias Sideboard.Accounts.Scope
  alias Sideboard.Discussions.Comment
  alias Sideboard.{Library, Policy, Repo}

  @authors [:author_user, :resolved_by_user, author_agent: :user, resolved_by_agent: :user]

  @doc """
  Lists an artifact's threads, oldest first, with replies and authors.

  Options:
    * `:status` - `:open` or `:resolved` to filter threads
  """
  def list_comments(%Scope{} = scope, artifact_id, opts \\ []) do
    with :ok <- Policy.authorize(scope, :read),
         {:ok, artifact} <- Library.get_artifact(scope, artifact_id) do
      replies = from(r in Comment, order_by: [asc: r.inserted_at, asc: r.id], preload: ^@authors)

      from(c in Comment,
        where: c.artifact_id == ^artifact.id and c.org_id == ^Scope.org_id(scope),
        where: is_nil(c.parent_id),
        order_by: [asc: c.inserted_at, asc: c.id],
        preload: ^[{:replies, replies} | @authors]
      )
      |> filter_status(opts[:status])
      |> Repo.all()
    else
      _ -> []
    end
  end

  defp filter_status(query, nil), do: query
  defp filter_status(query, status), do: where(query, [c], c.status == ^status)

  def get_comment(%Scope{} = scope, id) do
    with :ok <- Policy.authorize(scope, :read), do: fetch(scope, id)
  end

  @doc """
  Starts a thread on an artifact, anchored to the current version.
  """
  def add_comment(%Scope{} = scope, artifact_id, attrs) do
    with :ok <- Policy.authorize(scope, :comment),
         {:ok, artifact} <- Library.get_artifact(scope, artifact_id) do
      %Comment{
        org_id: artifact.org_id,
        artifact_id: artifact.id,
        anchor_version_number: artifact.current_version_number
      }
      |> put_author(scope)
      |> Comment.changeset(attrs)
      |> Repo.insert()
      |> preload_authors()
      |> broadcast(:created)
    end
  end

  @doc """
  Replies to a thread. Replying to a reply adds to the same thread.
  """
  def reply_to_comment(%Scope{} = scope, comment_id, attrs) do
    with :ok <- Policy.authorize(scope, :comment),
         {:ok, comment} <- fetch(scope, comment_id) do
      %Comment{
        org_id: comment.org_id,
        artifact_id: comment.artifact_id,
        parent_id: comment.parent_id || comment.id
      }
      |> put_author(scope)
      |> Comment.reply_changeset(attrs)
      |> Repo.insert()
      |> preload_authors()
      |> broadcast(:replied)
    end
  end

  @doc """
  Resolves a thread (resolving a reply resolves its thread), recording who
  resolved it.
  """
  def resolve_comment(%Scope{} = scope, comment_id) do
    set_status(scope, comment_id, :resolved, %{
      resolved_at: DateTime.utc_now(:second),
      resolved_by_user_id: scope.user && scope.user.id,
      resolved_by_agent_id: scope.agent && scope.agent.id
    })
  end

  def reopen_comment(%Scope{} = scope, comment_id) do
    set_status(scope, comment_id, :open, %{
      resolved_at: nil,
      resolved_by_user_id: nil,
      resolved_by_agent_id: nil
    })
  end

  defp set_status(scope, comment_id, status, changes) do
    with :ok <- Policy.authorize(scope, :comment),
         {:ok, comment} <- fetch(scope, comment_id),
         {:ok, thread} <- fetch(scope, comment.parent_id || comment.id) do
      thread
      |> Ecto.Changeset.change(Map.put(changes, :status, status))
      |> Repo.update()
      |> preload_authors()
      |> broadcast(status)
    end
  end

  defp put_author(comment, scope) do
    %{
      comment
      | author_user_id: scope.user && scope.user.id,
        author_agent_id: scope.agent && scope.agent.id
    }
  end

  defp fetch(scope, id) do
    with {:ok, id} <- Ecto.Type.cast(:id, id),
         %Comment{} = comment <- Repo.get_by(Comment, id: id, org_id: Scope.org_id(scope)) do
      {:ok, Repo.preload(comment, @authors)}
    else
      _ -> {:error, :not_found}
    end
  end

  defp preload_authors({:ok, comment}), do: {:ok, Repo.preload(comment, @authors, force: true)}
  defp preload_authors(result), do: result

  defp broadcast({:ok, comment} = result, event) do
    Phoenix.PubSub.broadcast(
      Sideboard.PubSub,
      Library.artifact_topic(comment.artifact_id),
      {:comment, %{event: event, artifact_id: comment.artifact_id, comment_id: comment.id}}
    )

    result
  end

  defp broadcast(result, _event), do: result
end
