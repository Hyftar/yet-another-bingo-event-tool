defmodule YabetWeb.Layouts.Admin do
  @moduledoc """
  The signed-in shell, used by every LiveView behind `YabetWeb.AdminAuth`.

  The navbar is daisyUI's, with the `navbar-start` / `navbar-center` /
  `navbar-end` parts: the nav itself lives in a dropdown at every breakpoint
  rather than as a row of buttons that runs out of room on a phone, the logo sits
  in the centre, and the right-hand side is the notification bell and signing
  out.
  """
  use YabetWeb, :html

  @doc """
  Wraps an admin page.

  ## Examples

      <Layouts.Admin.shell flash={@flash} current_user={@current_user} active={:dashboard}>
        <h1>Content</h1>
      </Layouts.Admin.shell>

  """
  attr :flash, :map, required: true, doc: "the map of flash messages"

  attr :current_user, :map,
    default: nil,
    doc: "the signed-in admin, a `Yabet.Accounts.User`"

  attr :active, :atom,
    default: nil,
    values: [nil, :dashboard, :submissions, :events, :players, :items, :admins],
    doc: "which top-level nav entry to highlight"

  slot :inner_block, required: true

  def shell(assigns) do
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
                <.link navigate={~p"/app/players"} class={[@active == :players && "menu-active"]}>
                  <.icon name="hero-users" class="size-4" />
                  {dgettext("layout", "Players")}
                </.link>
              </li>
              <li>
                <.link navigate={~p"/app/items"} class={[@active == :items && "menu-active"]}>
                  <.icon name="hero-archive-box" class="size-4" />
                  {dgettext("layout", "Items")}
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
              <Layouts.theme_toggle />
            </div>
          </div>
        </div>
      </div>

      <div class="navbar-center">
        <.link navigate={~p"/app"} class="btn btn-ghost gap-2 px-2">
          <img src={~p"/images/logo.svg"} width="28" height="28" alt="" />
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

    <Layouts.flash_group flash={@flash} />

    <%!-- Reports the browser's timezone so timestamps can be rendered in it.
    `YabetWeb.BrowserTimezone`, an `on_mount` hook on the admin live_session,
    validates what arrives and assigns it as `@timezone`. --%>
    <div id="browser-timezone" phx-hook=".BrowserTimezone" hidden></div>
    <script :type={Phoenix.LiveView.ColocatedHook} name=".BrowserTimezone">
      export default {
        mounted() {
          this.report()
        },
        // A live navigation remounts the hook, and the zone can change under a
        // session that outlives a flight, so it is pushed on both.
        reconnected() {
          this.report()
        },
        report() {
          const timezone = Intl.DateTimeFormat().resolvedOptions().timeZone
          if (timezone) {
            this.pushEvent("browser-timezone", {timezone: timezone})
          }
        }
      }
    </script>
    """
  end

  # The bell in the navbar. There is nothing to notify about yet, so it only ever
  # shows its empty state and carries no unread indicator: a badge with no way to
  # clear it would be worse than no badge.
  #
  # TODO: subscribe the LiveView to the `"submissions"` PubSub topic
  # `Yabet.Bingo` will broadcast on, pass the pending submissions down here as an
  # attr, and add `<span class="badge badge-xs badge-primary indicator-item">`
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
end
