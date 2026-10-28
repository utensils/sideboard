defmodule SideboardWeb.Plugs.HealthTest do
  use SideboardWeb.ConnCase, async: true

  test "answers for the app and internal hosts without a session", %{conn: conn} do
    for host <- ["localhost", "10.0.0.1"] do
      conn = conn |> Map.put(:host, host) |> get("/healthz")
      assert conn.status == 200
      assert conn.resp_body == "ok"
      assert get_resp_header(conn, "set-cookie") == []
    end
  end

  test "isn't part of the usercontent origin", %{conn: conn} do
    conn = conn |> Map.put(:host, SideboardWeb.UserContent.host()) |> get("/healthz")
    assert conn.status == 404
  end
end
