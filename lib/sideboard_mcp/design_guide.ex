defmodule SideboardMCP.DesignGuide do
  @moduledoc """
  The design guide in `priv/design_guide.md`, served as an MCP tool, resource
  and prompt.
  """

  @external_resource path = Path.join(:code.priv_dir(:sideboard), "design_guide.md")
  @guide File.read!(path)

  def uri, do: "sideboard://design-guide"
  def markdown, do: @guide
end
