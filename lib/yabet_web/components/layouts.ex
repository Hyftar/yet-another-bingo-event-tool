defmodule YabetWeb.Layouts do
  @moduledoc """
  Layouts and layout-adjacent components.

  Two shells live here:

    * `app/1` -- the public shell, used by the landing page.
    * `admin/1` -- the signed-in shell, used by every LiveView behind
      `YabetWeb.AdminAuth`.

  Both are built on daisyUI's `navbar` with the `navbar-start` /
  `navbar-center` / `navbar-end` parts, which is what keeps them from
  overflowing on a phone: the admin nav lives in a dropdown at every
  breakpoint rather than as a row of buttons that runs out of room.
  """
  use YabetWeb, :html

  # Embed all files in layouts/* within this module.
  # The default root.html.heex file contains the HTML
  # skeleton of your application, namely HTML headers
  # and other static content.
  embed_templates "layouts/*"

  @doc """
  The public shell: landing page and anything else a visitor can reach.

  ## Examples

      <Layouts.app flash={@flash}>
        <h1>Content</h1>
      </Layouts.app>

  """
  attr :flash, :map, required: true, doc: "the map of flash messages"

  attr :current_scope, :map,
    default: nil,
    doc: "the current [scope](https://phoenix.hexdocs.pm/scopes.html)"

  slot :inner_block, required: true

  def app(assigns) do
    ~H"""
    <header class="navbar border-b border-base-200 bg-base-100 px-4 sm:px-6 lg:px-8">
      <div class="navbar-start">
        <.link navigate={~p"/"} class="flex w-fit items-center gap-2">
          <img src={~p"/images/logo.svg"} width="32" height="22" alt="" />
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

    <%!-- The source link and the theme toggle sit here rather than in the
    navbar, which the design keeps down to the logo and the sign-in button. --%>
    <footer class="border-t border-base-200 px-4 py-8 text-sm text-base-content/60 sm:px-6 lg:px-8">
      <div class="mx-auto flex max-w-5xl flex-col gap-4 sm:flex-row sm:items-center sm:justify-between">
        <div class="flex flex-col gap-1">
          <span>{dgettext("layout", "YABET - Yet Another Bingo Event Tool")}</span>
          <span>{dgettext("layout", "Progress tracking powered by Wise Old Man")}</span>
        </div>
        <div class="flex items-center gap-3">
          <a
            href="https://github.com/hyftar/yet-another-bingo-event-tool"
            class="link link-hover"
          >
            {dgettext("layout", "Source")}
          </a>
          <.theme_toggle />
        </div>
      </div>
    </footer>

    <.flash_group flash={@flash} />
    """
  end

  @doc """
  The signed-in shell for the admin side of the app.

  ## Examples

      <Layouts.admin flash={@flash} current_user={@current_user} active={:dashboard}>
        <h1>Content</h1>
      </Layouts.admin>

  """
  attr :flash, :map, required: true, doc: "the map of flash messages"

  attr :current_user, :map,
    default: nil,
    doc: "the signed-in admin, a `Yabet.Accounts.User`"

  attr :active, :atom,
    default: nil,
    values: [nil, :dashboard, :submissions, :events, :admins],
    doc: "which top-level nav entry to highlight"

  slot :inner_block, required: true

  def admin(assigns) do
    ~H"""
    <header class="navbar border-b border-base-200 bg-base-100 px-2 sm:px-4 lg:px-6">
      <div class="navbar-start">
        <div class="dropdown">
          <div
            tabindex="0"
            role="button"
            class="btn btn-ghost btn-circle"
            aria-label={dgettext("layout", "Open navigation")}
          >
            <.icon name="hero-bars-3" class="size-5" />
          </div>
          <div
            tabindex="-1"
            class="dropdown-content z-10 mt-3 w-60 rounded-box border border-base-200 bg-base-100 p-2 shadow-lg"
          >
            <ul class="menu menu-sm w-full gap-1 p-0">
              <li :if={@current_user} class="menu-title truncate">
                {@current_user.username}
              </li>
              <li>
                <.link navigate={~p"/app"} class={[@active == :dashboard && "menu-active"]}>
                  <.icon name="hero-home" class="size-4" />
                  {dgettext("layout", "Dashboard")}
                </.link>
              </li>
              <li>
                <.link
                  navigate={~p"/app/submissions"}
                  class={[@active == :submissions && "menu-active"]}
                >
                  <.icon name="hero-inbox-stack" class="size-4" />
                  {dgettext("layout", "Submissions")}
                </.link>
              </li>
              <li>
                <.link navigate={~p"/app/admins"} class={[@active == :admins && "menu-active"]}>
                  <.icon name="hero-user-group" class="size-4" />
                  {dgettext("layout", "Admins")}
                </.link>
              </li>
            </ul>

            <div class="mt-2 flex items-center justify-between gap-2 border-t border-base-200 px-3 pt-3 pb-1">
              <span class="text-xs text-base-content/60">{dgettext("layout", "Theme")}</span>
              <.theme_toggle />
            </div>
          </div>
        </div>
      </div>

      <div class="navbar-center">
        <.link navigate={~p"/app"} class="btn btn-ghost gap-2 px-2">
          <img src={~p"/images/logo.svg"} width="28" height="19" alt="" />
          <span class="text-base font-semibold tracking-tight">YABET</span>
        </.link>
      </div>

      <div class="navbar-end gap-1">
        <.notifications_menu />
        <.link
          href={~p"/log-out"}
          method="delete"
          class="btn btn-ghost btn-sm"
          aria-label={dgettext("layout", "Sign out")}
        >
          <.icon name="hero-arrow-right-start-on-rectangle" class="size-4" />
          <span class="hidden sm:inline">{dgettext("layout", "Sign out")}</span>
        </.link>
      </div>
    </header>

    <main class="px-4 py-8 sm:px-6 lg:px-8">
      <div class="mx-auto max-w-6xl space-y-8">
        {render_slot(@inner_block)}
      </div>
    </main>

    <.flash_group flash={@flash} />
    """
  end

  # The bell in the admin navbar. There is nothing to notify about yet, so it
  # only ever shows its empty state and carries no unread indicator: a badge
  # with no way to clear it would be worse than no badge.
  #
  # TODO: subscribe the layout's LiveView to the `"submissions"` PubSub topic
  # `Yabet.Bingo` will broadcast on, pass the pending submissions down here as
  # an attr, and add `<span class="badge badge-xs badge-primary indicator-item">`
  # inside the `indicator` when the count is above zero.
  defp notifications_menu(assigns) do
    ~H"""
    <div class="dropdown dropdown-end">
      <div
        tabindex="0"
        role="button"
        class="btn btn-ghost btn-circle"
        aria-label={dgettext("layout", "Notifications")}
      >
        <div class="indicator">
          <.icon name="hero-bell" class="size-5" />
        </div>
      </div>
      <div
        tabindex="-1"
        class="dropdown-content z-10 mt-3 w-72 rounded-box border border-base-200 bg-base-100 p-4 shadow-lg"
      >
        <p class="text-sm font-medium">{dgettext("layout", "Notifications")}</p>
        <p class="mt-1 text-xs text-base-content/60">
          {dgettext("layout", "Nothing needs your attention right now.")}
        </p>
      </div>
    </div>
    """
  end

  @doc """
  Shows the flash group with standard titles and content.

  ## Examples

      <.flash_group flash={@flash} />
  """
  attr :flash, :map, required: true, doc: "the map of flash messages"
  attr :id, :string, default: "flash-group", doc: "the optional id of flash container"

  def flash_group(assigns) do
    ~H"""
    <div id={@id} aria-live="polite">
      <.flash kind={:info} flash={@flash} />
      <.flash kind={:error} flash={@flash} />

      <.flash
        id="client-error"
        kind={:error}
        title={dgettext("layout", "We can't find the internet")}
        phx-disconnected={
          show(".phx-client-error #client-error")
          |> JS.remove_attribute("hidden", to: ".phx-client-error #client-error")
        }
        phx-connected={hide("#client-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {dgettext("layout", "Attempting to reconnect")}
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>

      <.flash
        id="server-error"
        kind={:error}
        title={dgettext("layout", "Something went wrong!")}
        phx-disconnected={
          show(".phx-server-error #server-error")
          |> JS.remove_attribute("hidden", to: ".phx-server-error #server-error")
        }
        phx-connected={hide("#server-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {dgettext("layout", "Attempting to reconnect")}
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>
    </div>
    """
  end

  @doc """
  Provides dark vs light theme toggle based on themes defined in app.css.

  See <head> in root.html.heex which applies the theme before page load.
  """
  def theme_toggle(assigns) do
    ~H"""
    <div class="card relative flex flex-row items-center border-2 border-base-300 bg-base-300 rounded-full">
      <div class="absolute w-1/3 h-full rounded-full border-1 border-base-200 bg-base-100 brightness-200 left-0 [[data-theme=light]_&]:left-1/3 [[data-theme=dark]_&]:left-2/3 [[data-theme-source=system]_&]:!left-0 transition-[left]" />

      <button
        class="flex p-2 cursor-pointer w-1/3"
        phx-click={JS.dispatch("phx:set-theme")}
        data-phx-theme="system"
      >
        <.icon name="hero-computer-desktop-micro" class="size-4 opacity-75 hover:opacity-100" />
      </button>

      <button
        class="flex p-2 cursor-pointer w-1/3"
        phx-click={JS.dispatch("phx:set-theme")}
        data-phx-theme="light"
      >
        <.icon name="hero-sun-micro" class="size-4 opacity-75 hover:opacity-100" />
      </button>

      <button
        class="flex p-2 cursor-pointer w-1/3"
        phx-click={JS.dispatch("phx:set-theme")}
        data-phx-theme="dark"
      >
        <.icon name="hero-moon-micro" class="size-4 opacity-75 hover:opacity-100" />
      </button>
    </div>
    """
  end
end
