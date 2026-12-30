defmodule YabetWeb.BingoComponents.Pager do
  @moduledoc """
  Links to the previous and the next page of a list. Nothing when there is only one.
  """
  use Phoenix.Component
  use Gettext, backend: YabetWeb.Gettext

  alias Phoenix.LiveView.JS

  attr :id, :string, required: true
  attr :page, :integer, required: true
  attr :pages, :integer, required: true
  attr :path_to, :any, required: true, doc: "the path of a given page"
  attr :top, :string, required: true, doc: "what to focus on the new page, as a selector"

  def pager(assigns) do
    ~H"""
    <nav
      :if={@pages > 1}
      id={@id}
      aria-label={dgettext("bingo", "Pages")}
      class="flex items-center justify-center gap-3 text-sm"
    >
      <.page_link id="previous-page" enabled?={@page > 1} to={@path_to.(@page - 1)} top={@top}>
        {dgettext("bingo", "Previous")}
      </.page_link>
      <span class="tabular-nums">
        {dgettext("bingo", "Page %{page} of %{pages}", page: @page, pages: @pages)}
      </span>
      <.page_link id="next-page" enabled?={@page < @pages} to={@path_to.(@page + 1)} top={@top}>
        {dgettext("bingo", "Next")}
      </.page_link>
    </nav>
    """
  end

  attr :id, :string, required: true
  attr :enabled?, :boolean, required: true
  attr :to, :string, required: true
  attr :top, :string, required: true
  slot :inner_block, required: true

  # A patch leaves the scroll position alone, which would be the end of the new page.
  defp page_link(assigns) do
    ~H"""
    <.link
      :if={@enabled?}
      id={@id}
      patch={@to}
      phx-click={JS.focus(to: @top)}
      class="btn btn-sm"
    >
      {render_slot(@inner_block)}
    </.link>
    <span :if={not @enabled?} class="btn btn-sm btn-disabled" aria-disabled="true">
      {render_slot(@inner_block)}
    </span>
    """
  end
end
