defmodule YabetWeb.BrowserTimezone do
  @moduledoc """
  Puts the timezone the browser reported on the socket, as `@timezone`.

  Attached as an `on_mount` hook on the admin `live_session`, so every page
  behind it can hand `@timezone` to `YabetWeb.BingoFormat` without asking for it
  itself.

  ## How the value arrives

  A colocated hook in `YabetWeb.Layouts.Admin` reads
  `Intl.DateTimeFormat().resolvedOptions().timeZone` and pushes it once the
  socket connects. That means the first, static render is always UTC and the
  local times appear a moment later -- which is also why it defaults to UTC
  rather than to nothing: a page that renders before the push still has a zone to
  print.

  The pushed value is a string from the browser, so `Yabet.Timezone.known?/1`
  decides whether it is a zone at all before it is kept. An unknown one is
  dropped and the page stays on UTC.
  """

  import Phoenix.Component, only: [assign: 3]

  alias Phoenix.LiveView
  alias Yabet.Timezone

  @event "browser-timezone"

  @doc "The event name the colocated hook pushes. Used by the layout and by tests."
  def event, do: @event

  def on_mount(:assign_timezone, _params, _session, socket) do
    socket
    |> assign(:timezone, Timezone.utc())
    |> LiveView.attach_hook(:browser_timezone, :handle_event, &handle_event/3)
    |> then(&{:cont, &1})
  end

  defp handle_event(@event, %{"timezone" => timezone}, socket) do
    if Timezone.known?(timezone) do
      {:halt, assign(socket, :timezone, timezone)}
    else
      {:halt, socket}
    end
  end

  defp handle_event(_event, _params, socket), do: {:cont, socket}
end
