defmodule SideboardMCP.Prompts.DesignGuide do
  @moduledoc """
  Loads Sideboard's design guide into the conversation before you create or
  revise an artifact.
  """
  use Anubis.Server.Component, type: :prompt, title: "Sideboard design guide"

  alias Anubis.Server.Response

  schema do
  end

  @impl true
  def get_messages(_args, frame) do
    text =
      "Follow this design guide for any Sideboard artifact you create or edit.\n\n" <>
        SideboardMCP.DesignGuide.markdown()

    {:reply, Response.prompt("Sideboard design guide") |> Response.user_message(text), frame}
  end
end
