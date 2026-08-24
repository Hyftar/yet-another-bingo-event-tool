defmodule YabetWeb.Layouts do
  @moduledoc """
  Layouts and layout-adjacent components.

  Two shells live here:

    * `app/1` -- the public shell, used by the landing page.
    * `admin/1` -- the signed-in shell, used by every LiveView behind
      `YabetWeb.AdminAuth`.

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
    <header class="navbar bg-base-100 border-b border-base-200 px-4 sm:px-6 lg:px-8">
      <div class="flex-1">
        <.link navigate={~p"/"} class="flex w-fit items-center gap-2">
          <img src={~p"/images/logo.svg"} width="32" alt="" />
          <span class="text-base font-semibold tracking-tight">YABET</span>
        </.link>
      </div>
      <div class="flex-none">
        <ul class="flex items-center gap-2 px-1">
          <li>
            <a
              href="https://github.com/rumandcode/yet-another-bingo-event-tool"
              class="btn btn-ghost btn-sm"
            >
              {dgettext("layout", "Source")}
            </a>
          </li>
          <li><.theme_toggle /></li>
          <li>
            <.link navigate={~p"/log-in"} class="btn btn-primary btn-sm">
              {dgettext("layout", "Admin sign in")}
            </.link>
          </li>
        </ul>
      </div>
    </header>

    <main>
      {render_slot(@inner_block)}
    </main>

    <footer class="border-t border-base-200 px-4 py-8 text-sm text-base-content/60 sm:px-6 lg:px-8">
      <div class="mx-auto flex max-w-5xl flex-col gap-2 sm:flex-row sm:items-center sm:justify-between">
        <span>{dgettext("layout", "YABET - Yet Another Bingo Event Tool")}</span>
        <span>{dgettext("layout", "Progress tracking powered by Wise Old Man")}</span>
      </div>
    </footer>

    <.flash_group flash={@flash} />
    """
  end

  @doc """
  The signed-in shell for the admin side of the app.

  ## Examples

      <Layouts.admin flash={@flash} current_admin={@current_admin} active={:dashboard}>
        <h1>Content</h1>
      </Layouts.admin>

  """
  attr :flash, :map, required: true, doc: "the map of flash messages"

  attr :current_admin, :map,
    default: nil,
    doc: "the signed-in admin; a placeholder map until `Yabet.Accounts` exists"

  attr :active, :atom,
    default: nil,
    values: [nil, :dashboard, :submissions, :events],
    doc: "which top-level nav entry to highlight"

  slot :inner_block, required: true

  def admin(assigns) do
    ~H"""
    <header class="navbar bg-base-100 border-b border-base-200 px-4 sm:px-6 lg:px-8">
      <div class="flex-1 items-center gap-6">
        <.link navigate={~p"/app"} class="flex w-fit items-center gap-2">
          <img src={~p"/images/logo.svg"} width="28" alt="" />
          <span class="text-sm font-semibold tracking-tight">YABET</span>
        </.link>
        <nav class="hidden sm:block">
          <ul class="flex items-center gap-1">
            <li>
              <.link
                navigate={~p"/app"}
                class={["btn btn-ghost btn-sm", @active == :dashboard && "btn-active"]}
              >
                {dgettext("layout", "Dashboard")}
              </.link>
            </li>
            <li>
              <.link
                navigate={~p"/app/submissions"}
                class={["btn btn-ghost btn-sm", @active == :submissions && "btn-active"]}
              >
                {dgettext("layout", "Submissions")}
              </.link>
            </li>
          </ul>
        </nav>
      </div>
      <div class="flex-none">
        <ul class="flex items-center gap-2 px-1">
          <li><.theme_toggle /></li>
          <li :if={@current_admin} class="hidden text-xs text-base-content/60 sm:block">
            {@current_admin.email}
          </li>
          <li>
            <%!-- TODO: point at the real sign-out route once sessions exist. --%>
            <.link href={~p"/log-out"} method="delete" class="btn btn-ghost btn-sm">
              {dgettext("layout", "Sign out")}
            </.link>
          </li>
        </ul>
      </div>
    </header>

    <%!-- TODO: the placeholder auth banner goes away with `:placeholder_admin_auth`. --%>
    <div
      :if={Application.get_env(:yabet, :placeholder_admin_auth, false)}
      class="alert alert-warning rounded-none justify-start"
    >
      <.icon name="hero-exclamation-triangle" class="size-5" />
      <span class="text-sm">
        {dgettext(
          "layout",
          "Placeholder authentication is enabled: these pages are not actually protected."
        )}
      </span>
    </div>

    <main class="px-4 py-8 sm:px-6 lg:px-8">
      <div class="mx-auto max-w-6xl space-y-8">
        {render_slot(@inner_block)}
      </div>
    </main>

    <.flash_group flash={@flash} />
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
