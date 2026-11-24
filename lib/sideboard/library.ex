defmodule Sideboard.Library do
  @moduledoc """
  Folders, tags, artifacts and their immutable versions.

  Every function takes a `%Scope{}` whose org is set and only ever touches that
  org's rows. Reads need the `:read` permission and changes need `:write` (see
  `Sideboard.Policy`).

  Content changes are compare-and-swap: callers pass the version number they
  based their change on (`base_version`), and if the artifact has moved on
  they get `{:error, {:conflict, details}}` instead of overwriting someone
  else's work. People and agents go through the same path.
  """

  import Ecto.Query, warn: false

  alias Sideboard.Accounts.Scope
  alias Sideboard.Library.{Artifact, Diff, Draft, Folder, HTML, Tag, Version}
  alias Sideboard.Orgs.Organization
  alias Sideboard.{Policy, Repo}

  @version_summary_fields [
    :id,
    :artifact_id,
    :org_id,
    :number,
    :change_summary,
    :source,
    :restored_from_number,
    :author_user_id,
    :author_agent_id,
    :inserted_at
  ]

  @type conflict :: %{
          base_version: non_neg_integer(),
          current_version: non_neg_integer(),
          changes_since: [Version.t()]
        }

  ## Folders

  def list_folders(%Scope{} = scope) do
    if Policy.can?(scope, :read) do
      Repo.all(
        from f in Folder,
          where: f.org_id == ^Scope.org_id(scope),
          order_by: [asc: f.position, asc: f.name]
      )
    else
      []
    end
  end

  def get_folder(%Scope{} = scope, id) do
    with :ok <- Policy.authorize(scope, :read), do: fetch(scope, Folder, id)
  end

  def change_folder(%Folder{} = folder, attrs \\ %{}), do: Folder.changeset(folder, attrs)

  def create_folder(%Scope{} = scope, attrs) do
    with :ok <- Policy.authorize(scope, :write) do
      %Folder{org_id: Scope.org_id(scope)}
      |> Folder.changeset(attrs)
      |> validate_parent(scope)
      |> Repo.insert()
    end
  end

  @doc """
  Renames or moves a folder. Moving a folder under itself or one of its
  descendants is rejected.
  """
  def update_folder(%Scope{} = scope, id, attrs) do
    with :ok <- Policy.authorize(scope, :write),
         {:ok, folder} <- fetch(scope, Folder, id) do
      folder
      |> Folder.changeset(attrs)
      |> validate_parent(scope)
      |> Repo.update()
    end
  end

  @doc """
  Deletes a folder and its subfolders. Artifacts inside move to the root.
  """
  def delete_folder(%Scope{} = scope, id) do
    with :ok <- Policy.authorize(scope, :write),
         {:ok, folder} <- fetch(scope, Folder, id) do
      Repo.delete(folder)
    end
  end

  defp validate_parent(changeset, scope) do
    Ecto.Changeset.validate_change(changeset, :parent_id, fn :parent_id, parent_id ->
      parents = Map.new(list_folders(scope), &{&1.id, &1.parent_id})

      cond do
        not Map.has_key?(parents, parent_id) -> [parent_id: "does not exist"]
        changeset.data.id in lineage(parents, parent_id) -> [parent_id: "can't be inside itself"]
        true -> []
      end
    end)
  end

  # The folder and all its ancestors, bounded so corrupt data can't loop forever.
  defp lineage(parents, id, acc \\ [])
  defp lineage(_parents, nil, acc), do: acc

  defp lineage(parents, id, acc) do
    if id in acc or length(acc) > map_size(parents),
      do: acc,
      else: lineage(parents, parents[id], [id | acc])
  end

  ## Tags

  def list_tags(%Scope{} = scope) do
    if Policy.can?(scope, :read) do
      Repo.all(from t in Tag, where: t.org_id == ^Scope.org_id(scope), order_by: t.name)
    else
      []
    end
  end

  def create_tag(%Scope{} = scope, attrs) do
    with :ok <- Policy.authorize(scope, :write) do
      %Tag{org_id: Scope.org_id(scope)} |> Tag.changeset(attrs) |> Repo.insert()
    end
  end

  def delete_tag(%Scope{} = scope, id) do
    with :ok <- Policy.authorize(scope, :write),
         {:ok, tag} <- fetch(scope, Tag, id) do
      Repo.delete(tag)
    end
  end

  # Finds or creates tags by name (case-insensitively) in the scope's org.
  defp upsert_tags(_scope, []), do: []

  defp upsert_tags(scope, names) do
    org_id = Scope.org_id(scope)
    now = DateTime.utc_now(:second)
    rows = for name <- names, do: %{org_id: org_id, name: name, inserted_at: now, updated_at: now}

    Repo.insert_all(Tag, rows, on_conflict: :nothing, conflict_target: [:org_id, :name])

    Repo.all(
      from t in Tag,
        where: t.org_id == ^org_id and fragment("? = ANY(?::citext[])", t.name, ^names)
    )
  end

  defp normalize_tag_names(names) when is_list(names) do
    names
    |> Enum.filter(&is_binary/1)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == "" or String.length(&1) > 40))
    |> Enum.uniq_by(&String.downcase/1)
  end

  ## Artifacts

  @doc """
  Lists artifacts, most recently updated first.

  Options:
    * `:folder_id` - only artifacts directly in this folder
    * `:tag` - only artifacts with this tag name
  """
  def list_artifacts(%Scope{} = scope, opts \\ []) do
    if Policy.can?(scope, :read) do
      from(a in Artifact,
        where: a.org_id == ^Scope.org_id(scope),
        order_by: [desc: a.updated_at, desc: a.id],
        preload: [:tags]
      )
      |> filter_folder(opts[:folder_id])
      |> filter_tag(opts[:tag])
      |> Repo.all()
    else
      []
    end
  end

  defp filter_folder(query, nil), do: query
  defp filter_folder(query, folder_id), do: where(query, [a], a.folder_id == ^folder_id)

  defp filter_tag(query, nil), do: query

  defp filter_tag(query, name) do
    where(
      query,
      [a],
      a.id in subquery(
        from at in "artifact_tags",
          join: t in Tag,
          on: t.id == at.tag_id,
          where: fragment("? = ?::citext", t.name, ^name),
          select: at.artifact_id
      )
    )
  end

  @doc """
  Full-text search over title (weighted highest), description and the
  current version's visible text. Every word must match; the last one also
  matches as a prefix, so results come while typing. Best matches first.

  Options: `:folder_id`, `:tags` (artifacts must carry all of them), `:limit`
  (default 20, at most 50) and `:highlight`. Returns `{artifact, snippet}`
  pairs. The snippet is plain text, or with `highlight: true` a list of
  `{:match | :text, string}` segments for the UI to mark up (never HTML).
  """
  def search_artifacts(%Scope{} = scope, query, opts \\ []) do
    search_artifacts_page(scope, query, opts).results
  end

  @doc "Returns one page of matching artifacts, the total count and the next page number."
  def search_artifacts_page(%Scope{} = scope, query, opts) do
    if Policy.can?(scope, :read) do
      terms = search_terms(query)
      limit = opts |> Keyword.get(:limit, 20) |> min(50) |> max(1)
      page = max(Keyword.get(opts, :page, 1), 1)

      matches =
        from(a in Artifact,
          join: v in Version,
          on: v.id == a.current_version_id,
          where: a.org_id == ^Scope.org_id(scope)
        )
        |> filter_terms(terms)
        |> filter_folder(opts[:folder_id])
        |> filter_tags(opts[:tags] || [])

      total = Repo.aggregate(matches, :count)
      offset = min((page - 1) * limit, total)

      results =
        matches
        |> rank_and_snippet(terms)
        |> limit(^limit)
        |> offset(^offset)
        |> preload(:tags)
        |> Repo.all()
        |> Enum.map(fn {artifact, snippet} ->
          segments = highlight_segments(snippet || "")

          {artifact,
           if(opts[:highlight], do: segments, else: Enum.map_join(segments, &elem(&1, 1)))}
        end)

      %{results: results, total: total, next_page: if(page * limit < total, do: page + 1)}
    else
      %{results: [], total: 0, next_page: nil}
    end
  end

  # Letters and digits only, so terms are safe to hand to to_tsquery.
  defp search_terms(query) do
    ~r/[\p{L}\p{N}]+/u
    |> Regex.scan(to_string(query))
    |> List.flatten()
    |> Enum.take(8)
  end

  defp tsquery(terms), do: Enum.map_join(terms, " & ", &(&1 <> ":*"))

  defp filter_terms(query, terms) do
    Enum.reduce(terms, query, fn term, query ->
      term = term <> ":*"

      where(
        query,
        [a],
        fragment(
          "? @@ (to_tsquery('english', ?) || to_tsquery('simple', ?))",
          a.search_vector,
          ^term,
          ^term
        )
      )
    end)
  end

  @start_sel "\uE000"
  @stop_sel "\uE001"
  @headline_options "StartSel=#{@start_sel}, StopSel=#{@stop_sel}, MaxWords=30, MinWords=12, MaxFragments=2, FragmentDelimiter=\" … \""

  defp rank_and_snippet(query, []) do
    from([a, v] in query,
      order_by: [desc: a.updated_at, desc: a.id],
      select: {a, fragment("left(?, 200)", v.text_content)}
    )
  end

  defp rank_and_snippet(query, terms) do
    q = tsquery(terms)

    from([a, v] in query,
      order_by: [
        desc:
          fragment(
            "ts_rank_cd(?, to_tsquery('english', ?) || to_tsquery('simple', ?))",
            a.search_vector,
            ^q,
            ^q
          ),
        desc: a.updated_at,
        desc: a.id
      ],
      select:
        {a,
         fragment(
           "ts_headline('english', left(?, 100000), to_tsquery('english', ?) || to_tsquery('simple', ?), ?)",
           v.text_content,
           ^q,
           ^q,
           ^@headline_options
         )}
    )
  end

  defp highlight_segments(snippet) do
    snippet
    |> String.split(@start_sel)
    |> Enum.with_index()
    |> Enum.flat_map(fn
      {text, 0} ->
        [{:text, text}]

      {part, _} ->
        case String.split(part, @stop_sel, parts: 2) do
          [match, rest] -> [{:match, match}, {:text, rest}]
          [text] -> [{:text, text}]
        end
    end)
    |> Enum.reject(fn {_, text} -> text == "" end)
  end

  defp filter_tags(query, tags), do: Enum.reduce(tags, query, &filter_tag(&2, &1))

  def get_artifact(%Scope{} = scope, id) do
    with :ok <- Policy.authorize(scope, :read),
         {:ok, artifact} <- fetch(scope, Artifact, id) do
      {:ok, Repo.preload(artifact, [:tags, :folder])}
    end
  end

  def get_artifact_by_slug(%Scope{} = scope, slug) when is_binary(slug) do
    with :ok <- Policy.authorize(scope, :read) do
      case Repo.get_by(Artifact, org_id: Scope.org_id(scope), slug: slug) do
        nil -> {:error, :not_found}
        artifact -> {:ok, Repo.preload(artifact, [:tags, :folder])}
      end
    end
  end

  @doc """
  Creates an artifact and its first version in one transaction.

  Takes `title`, `description`, `folder_id`, `tags` (a list of names), `html`,
  `change_summary` and `source`. Without a title, the HTML `<title>` is used.
  """
  def create_artifact(%Scope{} = scope, attrs) do
    attrs = stringify(attrs)
    attrs = Map.put_new_lazy(attrs, "title", fn -> HTML.title(attrs["html"] || "") end)

    with :ok <- Policy.authorize(scope, :write),
         :ok <- check_folder(scope, attrs) do
      Repo.transact(fn -> do_create_artifact(scope, attrs) end)
      |> broadcast_version()
    end
  end

  defp do_create_artifact(scope, attrs) do
    artifact = %Artifact{org_id: Scope.org_id(scope), created_by_user_id: user_id(scope)}

    with {:ok, artifact} <- Repo.insert(Artifact.create_changeset(artifact, attrs)),
         {:ok, version} <- insert_version(scope, artifact, 1, attrs) do
      %{artifact | tags: []}
      |> Ecto.Changeset.change(current_version_id: version.id, current_version_number: 1)
      |> put_tags(scope, attrs)
      |> Repo.update()
    end
  end

  @doc """
  Adds a new version on top of `base_version` with the given `html`.

  Returns `{:ok, artifact}` with the artifact pointing at the new version, or
  `{:error, {:conflict, details}}` when `base_version` is not the current
  version. The row lock makes concurrent writers queue, and the unique index
  on `(artifact_id, number)` backs the check up.
  """
  def create_version(%Scope{} = scope, artifact_id, base_version, attrs)
      when is_integer(base_version) do
    attrs = stringify(attrs)
    write_version(scope, artifact_id, base_version, fn _current -> {:ok, attrs} end)
  end

  @doc """
  Applies targeted replacements to the current HTML and saves the result as a
  new version on top of `base_version`.

  Each edit is `%{old_string: ..., new_string: ...}`. Edits apply in order,
  and each `old_string` must occur exactly once in the document as it stands
  after the previous edits. Otherwise nothing is saved and the result is
  `{:error, {:edit_failed, %{index: i, matches: n}}}` (0-based index).
  """
  def edit_artifact(%Scope{} = scope, artifact_id, base_version, edits, attrs \\ %{})
      when is_integer(base_version) and is_list(edits) do
    attrs = stringify(attrs)

    write_version(scope, artifact_id, base_version, fn current ->
      with {:ok, html} <- apply_edits(current.html, edits) do
        {:ok, Map.put(attrs, "html", html)}
      end
    end)
  end

  @doc """
  Applies edits to HTML. See `edit_artifact/5`.
  """
  def apply_edits(html, edits) do
    edits
    |> Enum.with_index()
    |> Enum.reduce_while({:ok, html}, fn {edit, index}, {:ok, html} ->
      old = edit_field(edit, :old_string)
      new = edit_field(edit, :new_string) || ""

      case occurrences(html, old) do
        1 -> {:cont, {:ok, String.replace(html, old, new)}}
        n -> {:halt, {:error, {:edit_failed, %{index: index, matches: n}}}}
      end
    end)
  end

  defp edit_field(edit, key), do: Map.get(edit, key, Map.get(edit, Atom.to_string(key)))

  defp occurrences(_html, old) when old in [nil, ""], do: 0
  defp occurrences(html, old), do: length(:binary.matches(html, old))

  @doc """
  Makes version `number` current again by copying it into a new version.
  History is never rewritten.
  """
  def restore_version(%Scope{} = scope, artifact_id, number, base_version, attrs \\ %{})
      when is_integer(number) and is_integer(base_version) do
    attrs = stringify(attrs)

    write_version(scope, artifact_id, base_version, fn current ->
      case Repo.get_by(Version, artifact_id: current.artifact_id, number: number) do
        nil ->
          {:error, :version_not_found}

        old ->
          {:ok,
           attrs
           |> Map.put_new("change_summary", "Restored version #{number}")
           |> Map.merge(%{
             "html" => old.html,
             "source" => :restore,
             "restored_from_number" => number
           })}
      end
    end)
  end

  # Locks the artifact, checks the base, builds the new version's attrs from
  # the current version with `build`, and inserts it, all in one transaction.
  defp write_version(scope, artifact_id, base_version, build) do
    with :ok <- Policy.authorize(scope, :write) do
      Repo.transact(fn -> do_write_version(scope, artifact_id, base_version, build) end)
      |> handle_stale(scope, artifact_id, base_version)
      |> broadcast_version()
    end
  end

  defp do_write_version(scope, artifact_id, base_version, build) do
    with {:ok, artifact} <- lock_artifact(scope, artifact_id),
         :ok <- check_base(artifact, base_version),
         {:ok, attrs} <- build.(Repo.get!(Version, artifact.current_version_id)),
         number = artifact.current_version_number + 1,
         {:ok, version} <- insert_version(scope, artifact, number, attrs) do
      artifact
      |> Ecto.Changeset.change(current_version_id: version.id, current_version_number: number)
      |> Repo.update()
    end
  end

  @doc """
  Changes title, description, folder or tags. Both the HTML version and the
  metadata revision must match the caller's read. Legacy calls without a
  revision target the initial metadata revision. A successful metadata write
  advances its revision independently of HTML history.
  """
  def update_artifact(
        %Scope{} = scope,
        artifact_id,
        base_version,
        attrs,
        base_metadata_revision \\ 1
      )
      when is_integer(base_version) and is_integer(base_metadata_revision) do
    attrs = stringify(attrs)

    with :ok <- Policy.authorize(scope, :write),
         :ok <- check_folder(scope, attrs) do
      result =
        Repo.transact(fn ->
          do_update_artifact(scope, artifact_id, base_version, attrs, base_metadata_revision)
        end)

      with {:ok, artifact} <- handle_stale(result, scope, artifact_id, base_version) do
        broadcast_library_change(artifact)
        {:ok, artifact}
      end
    end
  end

  defp do_update_artifact(scope, artifact_id, base_version, attrs, revision) do
    with {:ok, artifact} <- lock_artifact(scope, artifact_id),
         :ok <- check_base(artifact, base_version),
         :ok <- check_metadata_revision(artifact, revision) do
      artifact
      |> Repo.preload(:tags)
      |> Artifact.changeset(attrs)
      |> put_tags(scope, attrs)
      |> Ecto.Changeset.put_change(:metadata_revision, revision + 1)
      |> Repo.update()
    end
  end

  defp check_metadata_revision(%Artifact{metadata_revision: revision}, revision), do: :ok

  defp check_metadata_revision(artifact, base) do
    {:error,
     {:metadata_conflict,
      %{base_metadata_revision: base, current_metadata_revision: artifact.metadata_revision}}}
  end

  def delete_artifact(%Scope{} = scope, artifact_id) do
    with :ok <- Policy.authorize(scope, :write),
         {:ok, artifact} <- fetch(scope, Artifact, artifact_id) do
      with {:ok, deleted} <- Repo.delete(artifact) do
        broadcast_library_change(deleted)
        {:ok, deleted}
      end
    end
  end

  def change_artifact(%Artifact{} = artifact, attrs \\ %{}),
    do: Artifact.changeset(artifact, attrs)

  defp lock_artifact(scope, artifact_id) do
    with {:ok, id} <- cast_id(artifact_id),
         %Artifact{} = artifact <-
           Repo.one(
             from a in Artifact,
               where: a.id == ^id and a.org_id == ^Scope.org_id(scope),
               lock: "FOR UPDATE"
           ) do
      {:ok, artifact}
    else
      _ -> {:error, :not_found}
    end
  end

  defp check_base(%Artifact{current_version_number: base}, base), do: :ok
  defp check_base(_artifact, _base), do: {:error, :stale}

  defp insert_version(scope, artifact, number, attrs) do
    %Version{
      org_id: artifact.org_id,
      artifact_id: artifact.id,
      number: number,
      author_user_id: user_id(scope),
      author_agent_id: agent_id(scope)
    }
    |> Version.changeset(attrs)
    |> Repo.insert()
    |> case do
      {:error, %{errors: [number: {_, [constraint: :unique] ++ _}]}} -> {:error, :stale}
      result -> result
    end
  end

  # Conflict details are read after the transaction rolled back, so they show
  # what the caller missed.
  defp handle_stale({:error, :stale}, scope, artifact_id, base_version) do
    {:ok, artifact_id} = cast_id(artifact_id)

    current =
      Repo.one!(
        from a in Artifact,
          where: a.id == ^artifact_id and a.org_id == ^Scope.org_id(scope),
          select: a.current_version_number
      )

    {:error,
     {:conflict,
      %{
        base_version: base_version,
        current_version: current,
        changes_since: list_versions(scope, artifact_id, after: base_version)
      }}}
  end

  defp handle_stale(result, _scope, _artifact_id, _base_version), do: result

  defp check_folder(scope, %{"folder_id" => folder_id}) when folder_id not in [nil, ""] do
    case fetch(scope, Folder, folder_id) do
      {:ok, _folder} -> :ok
      {:error, :not_found} -> {:error, :folder_not_found}
    end
  end

  defp check_folder(_scope, _attrs), do: :ok

  defp put_tags(changeset, scope, %{"tags" => names}) when is_list(names) do
    Ecto.Changeset.put_assoc(changeset, :tags, upsert_tags(scope, normalize_tag_names(names)))
  end

  defp put_tags(changeset, _scope, _attrs), do: changeset

  ## Versions

  @doc """
  Lists an artifact's versions, newest first, without their HTML.

  Options:
    * `:after` - only versions with a number greater than this
  """
  def list_versions(%Scope{} = scope, artifact_id, opts \\ []) do
    with true <- Policy.can?(scope, :read),
         {:ok, artifact_id} <- cast_id(artifact_id) do
      from(v in Version,
        where: v.artifact_id == ^artifact_id and v.org_id == ^Scope.org_id(scope),
        where: v.number > ^Keyword.get(opts, :after, 0),
        order_by: [desc: v.number],
        select: struct(v, ^@version_summary_fields),
        preload: [:author_user, author_agent: :user]
      )
      |> Repo.all()
    else
      _ -> []
    end
  end

  @doc """
  Gets one version, with its HTML. `number` defaults to the current version.
  """
  def get_version(%Scope{} = scope, artifact_id, number \\ :current) do
    with :ok <- Policy.authorize(scope, :read),
         {:ok, artifact_id} <- cast_id(artifact_id) do
      org_id = Scope.org_id(scope)

      query =
        from v in Version,
          join: a in Artifact,
          on: a.id == v.artifact_id,
          where: v.artifact_id == ^artifact_id and v.org_id == ^org_id and a.org_id == ^org_id,
          preload: [:author_user, author_agent: :user]

      query =
        case number do
          :current -> where(query, [v, a], v.id == a.current_version_id)
          n when is_integer(n) -> where(query, [v], v.number == ^n)
        end

      case Repo.one(query) do
        nil -> {:error, :not_found}
        version -> {:ok, version}
      end
    end
  end

  @doc """
  Fetches a version for the usercontent origin, which has no user session.

  The caller holds a signed, short-lived capability naming all three ids, so
  this is the one lookup without a `%Scope{}`; it still requires the ids to
  agree with each other. Returns the version with the org (for its CDN
  allowlist).
  """
  def get_version_by_capability(org_id, artifact_id, version_id) do
    from(v in Version,
      join: o in Organization,
      on: o.id == v.org_id,
      where: v.id == ^version_id and v.artifact_id == ^artifact_id and v.org_id == ^org_id,
      select: {v, o}
    )
    |> Repo.one()
  end

  @doc """
  A "+N −M lines" summary of what changed between two versions.
  """
  def diff_summary(%Scope{} = scope, artifact_id, from_number, to_number) do
    with {:ok, from} <- get_version(scope, artifact_id, from_number),
         {:ok, to} <- get_version(scope, artifact_id, to_number) do
      {:ok, Diff.summary(from.html, to.html)}
    end
  end

  @doc """
  The line diff between two versions, as `Sideboard.Library.Diff.hunks/3`.
  """
  def diff_versions(%Scope{} = scope, artifact_id, from_number, to_number) do
    with {:ok, from} <- get_version(scope, artifact_id, from_number),
         {:ok, to} <- get_version(scope, artifact_id, to_number) do
      {:ok, Diff.hunks(from.html, to.html)}
    end
  end

  ## Share links

  @doc """
  Turns the artifact's public link on, minting a token the first time, or
  a new one (so old links stop working) with `regenerate: true`. Needs
  `:write`.
  """
  def share_artifact(%Scope{} = scope, artifact_id, opts \\ []) do
    with :ok <- Policy.authorize(scope, :write),
         {:ok, artifact} <- fetch(scope, Artifact, artifact_id) do
      token =
        if artifact.share_token && !opts[:regenerate],
          do: artifact.share_token,
          else: Base.url_encode64(:crypto.strong_rand_bytes(24), padding: false)

      artifact
      |> Ecto.Changeset.change(visibility: :public_link, share_token: token)
      |> Repo.update()
      |> broadcast_share()
    end
  end

  @doc """
  Turns the public link off and forgets its token, so sharing again makes a
  new link and the old one never comes back.
  """
  def unshare_artifact(%Scope{} = scope, artifact_id) do
    with :ok <- Policy.authorize(scope, :write),
         {:ok, artifact} <- fetch(scope, Artifact, artifact_id) do
      artifact
      |> Ecto.Changeset.change(visibility: :org, share_token: nil)
      |> Repo.update()
      |> broadcast_share()
    end
  end

  @doc """
  The artifact behind a public link, or `{:error, :not_found}` if the link
  is unknown or turned off. The one artifact lookup without a `%Scope{}`:
  the token is the capability.
  """
  def get_shared_artifact(token) when is_binary(token) and byte_size(token) in 16..64 do
    case Repo.get_by(Artifact, share_token: token, visibility: :public_link) do
      nil -> {:error, :not_found}
      artifact -> {:ok, artifact}
    end
  end

  def get_shared_artifact(_token), do: {:error, :not_found}

  ## Drafts

  # Existing preview callers share a single slot per user and artifact.
  @legacy_session "00000000-0000-0000-0000-000000000000"

  def put_draft(scope, artifact_id, html),
    do: put_draft(scope, artifact_id, html, @legacy_session, nil)

  @doc "Saves this editor's private draft and its published baseline for preview and recovery."
  def put_draft(
        %Scope{user: %{id: user_id}} = scope,
        artifact_id,
        html,
        session_key,
        base_version,
        comparing \\ false
      )
      when is_binary(html) do
    with :ok <- Policy.authorize(scope, :write),
         {:ok, artifact} <- fetch(scope, Artifact, artifact_id) do
      %Draft{
        org_id: artifact.org_id,
        artifact_id: artifact.id,
        user_id: user_id,
        session_key: session_key,
        base_version: base_version,
        comparing: comparing
      }
      |> Draft.changeset(%{html: html})
      |> Repo.insert(
        on_conflict: {:replace, [:html, :base_version, :comparing, :updated_at]},
        conflict_target: [:artifact_id, :user_id, :session_key],
        returning: true
      )
    end
  end

  @doc "Lists only the caller's saved drafts, without loading the documents."
  def list_drafts(scope, artifact_id) do
    if Policy.can?(scope, :write) do
      from(d in owned_drafts(scope, artifact_id),
        order_by: [desc: d.updated_at, desc: d.id],
        select: map(d, [:id, :updated_at, :base_version])
      )
      |> Repo.all()
    else
      []
    end
  end

  @doc """
  Moves a saved draft into a new editing session. If its original editor is
  still open, copy the draft instead so each tab retains its own preview.
  """
  def resume_draft(scope, artifact_id, id, session_key, active_sessions) do
    with :ok <- Policy.authorize(scope, :write),
         {:ok, id} <- cast_id(id) do
      Repo.transact(fn ->
        copy_or_move_draft(scope, artifact_id, id, session_key, active_sessions)
      end)
    end
  end

  defp copy_or_move_draft(scope, artifact_id, id, session_key, active_sessions) do
    query = from(d in owned_drafts(scope, artifact_id), where: d.id == ^id, lock: "FOR UPDATE")

    with %Draft{} = draft <- Repo.one(query),
         {:ok, copy} <-
           put_draft(
             scope,
             artifact_id,
             draft.html,
             session_key,
             draft.base_version,
             draft.comparing
           ) do
      unless draft.session_key in active_sessions, do: Repo.delete!(draft)
      {:ok, copy}
    else
      nil -> {:error, :not_found}
      error -> error
    end
  end

  def delete_draft(scope, artifact_id, session_key \\ @legacy_session) do
    with {:ok, id} <- cast_id(artifact_id) do
      from(d in owned_drafts(scope, id), where: d.session_key == ^session_key)
      |> Repo.delete_all()

      :ok
    end
  end

  defp owned_drafts(%Scope{user: %{id: user_id}} = scope, artifact_id) do
    from d in Draft,
      where:
        d.artifact_id == ^artifact_id and d.user_id == ^user_id and
          d.org_id == ^Scope.org_id(scope)
  end

  @doc """
  Fetches a draft for the usercontent origin, like
  `get_version_by_capability/3`. Returns the draft with its org.
  """
  def get_draft_by_capability(org_id, artifact_id, draft_id) do
    from(d in Draft,
      join: o in Organization,
      on: o.id == d.org_id,
      where: d.id == ^draft_id and d.artifact_id == ^artifact_id and d.org_id == ^org_id,
      select: {d, o}
    )
    |> Repo.one()
  end

  ## PubSub

  def subscribe_library(%Scope{} = scope) do
    with :ok <- Policy.authorize(scope, :read) do
      Phoenix.PubSub.subscribe(Sideboard.PubSub, "library:#{Scope.org_id(scope)}")
    end
  end

  def broadcast_library_change(%Artifact{org_id: org_id}) do
    Phoenix.PubSub.broadcast(Sideboard.PubSub, "library:#{org_id}", :library_changed)
  end

  def artifact_topic(artifact_id), do: "artifact:#{artifact_id}"

  @doc """
  Subscribes the caller to new-version events for an artifact it can read.
  """
  def subscribe_artifact(%Scope{} = scope, artifact_id) do
    with {:ok, _artifact} <- get_artifact(scope, artifact_id) do
      Phoenix.PubSub.subscribe(Sideboard.PubSub, artifact_topic(artifact_id))
    end
  end

  defp broadcast_version({:ok, %Artifact{} = artifact} = result) do
    broadcast_library_change(artifact)

    Phoenix.PubSub.broadcast(
      Sideboard.PubSub,
      artifact_topic(artifact.id),
      {:artifact_version, %{artifact_id: artifact.id, number: artifact.current_version_number}}
    )

    result
  end

  defp broadcast_version(result), do: result

  defp broadcast_share({:ok, %Artifact{} = artifact} = result) do
    broadcast_library_change(artifact)

    Phoenix.PubSub.broadcast(
      Sideboard.PubSub,
      artifact_topic(artifact.id),
      {:share_changed, %{artifact_id: artifact.id}}
    )

    result
  end

  defp broadcast_share(result), do: result

  ## Helpers

  defp fetch(scope, schema, id) do
    with {:ok, id} <- cast_id(id),
         %{} = record <- Repo.get_by(schema, id: id, org_id: Scope.org_id(scope)) do
      {:ok, record}
    else
      _ -> {:error, :not_found}
    end
  end

  defp cast_id(id) do
    case Ecto.Type.cast(:id, id) do
      {:ok, id} -> {:ok, id}
      :error -> {:error, :not_found}
    end
  end

  defp user_id(%Scope{user: %{id: id}}), do: id
  defp user_id(_scope), do: nil

  defp agent_id(%Scope{agent: %{id: id}}), do: id
  defp agent_id(_scope), do: nil

  defp stringify(attrs), do: Map.new(attrs, fn {k, v} -> {to_string(k), v} end)
end
