defmodule YabetWeb.Layouts.Landing do
  @moduledoc """
  The public shell: the landing page, signing in, and redeeming an invitation.

  The navbar is daisyUI's, down to a logo on the left and the sign-in button on
  the right. The source link and the theme toggle sit in the footer instead, so
  there is nothing in the bar that has to be given up on a narrow screen.
  """
  use YabetWeb, :html

  @doc """
  Wraps a public page.

  ## Examples

      <Layouts.Landing.shell flash={@flash}>
        <h1>Content</h1>
      </Layouts.Landing.shell>

  """
  attr :flash, :map, required: true, doc: "the map of flash messages"

  attr :current_scope, :map,
    default: nil,
    doc: "the current [scope](https://phoenix.hexdocs.pm/scopes.html)"

  slot :inner_block, required: true

  def shell(assigns) do
    ~H"""
    <header class="navbar border-b border-base-200 bg-base-100 px-4 sm:px-6 lg:px-8">
      <div class="navbar-start">
        <.link navigate={~p"/"} class="flex w-fit items-center gap-2">
          <img src={~p"/images/logo.svg"} width="32" height="32" alt="" />
          <span class="text-base font-semibold tracking-tight">YABET</span>
        </.link>
      </div>
      <div class="navbar-end">
        <.link navigate={~p"/log-in"} class="btn btn-primary btn-sm">
          {dgettext("layout", "Admin sign in")}
        </.link>
      </div>
    </header>

    <main>
      {render_slot(@inner_block)}
    </main>

    <footer class="border-t border-base-200 px-4 py-8 text-sm text-base-content/60 sm:px-6 lg:px-8">
      <div class="mx-auto flex max-w-5xl flex-col gap-4 sm:flex-row sm:items-center sm:justify-between">
        <div class="flex flex-col gap-1">
          <span>{dgettext("layout", "YABET - Yet Another Bingo Event Tool")}</span>
          <span>{dgettext("layout", "Progress tracking powered by Wise Old Man")}</span>
        </div>
        <div class="flex items-center gap-3">
          <a href="https://github.com/hyftar/yet-another-bingo-event-tool" class="link link-hover">
            {dgettext("layout", "Source")}
          </a>
          <Layouts.theme_toggle />
        </div>
      </div>
    </footer>

    <Layouts.flash_group flash={@flash} />
    """
  end
end
