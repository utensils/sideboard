defmodule SideboardWeb.PageControllerTest do
  use SideboardWeb.ConnCase

  test "GET /", %{conn: conn} do
    conn = get(conn, ~p"/")
    assert html_response(conn, 200) =~ "A shared space for agent-made artifacts"
  end
end
