defmodule SideboardMCP.Resources.DesignGuide do
  @moduledoc """
  How to build artifacts that look good in Sideboard: format, theme tokens,
  typography, components, accessibility and editing etiquette.
  """
  use Anubis.Server.Component,
    type: :resource,
    uri: "sideboard://design-guide",
    name: "design_guide",
    title: "Sideboard design guide",
    mime_type: "text/markdown"

  alias Anubis.Server.Response

  @impl true
  def read(_params, frame) do
    {:reply, Response.text(Response.resource(), SideboardMCP.DesignGuide.markdown()), frame}
  end
end
