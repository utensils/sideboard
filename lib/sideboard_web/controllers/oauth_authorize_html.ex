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

  def scope_icon("artifacts:read"), do: "hero-eye"
  def scope_icon("artifacts:write"), do: "hero-pencil"
  def scope_icon("comments:write"), do: "hero-chat-bubble-left-right"
  def scope_icon(_scope), do: "hero-key"

  def scope_style("artifacts:read"), do: "bg-primary/10 text-primary"
  def scope_style("artifacts:write"), do: "bg-agent-soft text-agent-ink"
  def scope_style("comments:write"), do: "bg-highlight-soft text-highlight-ink"
  def scope_style(_scope), do: "bg-base-200 text-base-content/70"
end
