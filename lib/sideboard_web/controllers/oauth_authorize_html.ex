defmodule SideboardWeb.OAuthAuthorizeHTML do
  @moduledoc """
  The OAuth consent and error pages.
  """
  use SideboardWeb, :html

  embed_templates "oauth_authorize_html/*"

  @scope_descriptions %{
    "artifacts:read" => "Read artifacts, folders, versions and comments",
    "artifacts:write" => "Create, edit and restore artifacts and folders",
    "comments:write" => "Add, reply to and resolve comments"
  }

  def scope_description(scope), do: Map.get(@scope_descriptions, scope, scope)
end
