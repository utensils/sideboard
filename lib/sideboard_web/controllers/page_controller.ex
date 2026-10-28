defmodule SideboardWeb.PageController do
  use SideboardWeb, :controller

  def home(conn, _params) do
    render(conn, :home)
  end
end
