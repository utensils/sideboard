defmodule Sideboard.LibraryFixtures do
  @moduledoc """
  Test helpers for folders, tags, artifacts and versions.
  """

  alias Sideboard.Library

  def html_fixture(body \\ "Hello"),
    do: "<!doctype html><html><head><title>Doc</title></head><body><p>#{body}</p></body></html>"

  def artifact_fixture(scope, attrs \\ %{}) do
    attrs =
      Enum.into(attrs, %{
        title: "Artifact #{System.unique_integer([:positive])}",
        html: html_fixture(),
        source: :mcp
      })

    {:ok, artifact} = Library.create_artifact(scope, attrs)
    artifact
  end

  def folder_fixture(scope, attrs \\ %{}) do
    attrs = Enum.into(attrs, %{name: "Folder #{System.unique_integer([:positive])}"})
    {:ok, folder} = Library.create_folder(scope, attrs)
    folder
  end
end
