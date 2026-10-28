defmodule SideboardMCP.Tools.GetDesignGuide do
  @moduledoc """
  Returns Sideboard's design guide (Markdown): the single-file HTML format,
  the CDN allowlist rules, how to use the workspace theme, typography,
  layout, when to use charts/tables/callouts, accessibility, and how to edit
  other people's artifacts safely. Read it before creating an artifact or
  making a substantial edit. Also available as the resource
  `sideboard://design-guide` and the prompt `design_guide`.
  """
  use Anubis.Server.Component,
    type: :tool,
    annotations: %{"readOnlyHint" => true, "openWorldHint" => false}

  alias SideboardMCP.{DesignGuide, Reply}

  schema do
  end

  @doc "The `Sideboard.Policy` action this tool needs."
  def required_action, do: :read

  @impl true
  def execute(_params, frame) do
    Reply.authorized(frame, required_action(), fn _scope ->
      Reply.ok(
        frame,
        %{uri: DesignGuide.uri(), markdown: DesignGuide.markdown()},
        DesignGuide.markdown()
      )
    end)
  end
end
