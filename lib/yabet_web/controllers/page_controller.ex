defmodule YabetWeb.PageController do
  use YabetWeb, :controller

  @doc "The public landing page explaining how a YABET event runs."
  def home(conn, _params) do
    render(conn, :home)
  end
end
