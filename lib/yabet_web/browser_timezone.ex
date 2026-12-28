defmodule YabetWeb.BrowserTimezone do
  @moduledoc """
  Puts the timezone the browser reported on the socket, as `@timezone`.

  Attached as an `on_mount` hook on the admin `live_session`, so every page
  behind it can hand `@timezone` to `YabetWeb.BingoFormat` without asking for it
  itself.

  ## How the value arrives

  `assets/js/app.js` sends `Intl.DateTimeFormat().resolvedOptions().timeZone` with
  the socket's connect params, so it is there from the first connected mount. It
  has to be: after a reconnect LiveView replays a half-filled form before any
  hook runs, and its local datetimes would be read as UTC.

  A colocated hook in `YabetWeb.Layouts.Admin` also pushes it, which covers a
  zone that changes while the page is open.

  The static render has neither and is always UTC.

  The value is a string from the browser, so `Yabet.Timezone.known?/1`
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
    |> assign(:timezone, connect_timezone(socket))
    |> LiveView.attach_hook(:browser_timezone, :handle_event, &handle_event/3)
    |> then(&{:cont, &1})
  end

  defp connect_timezone(socket) do
    with true <- LiveView.connected?(socket),
         %{"timezone" => timezone} when is_binary(timezone) <-
           LiveView.get_connect_params(socket),
         true <- Timezone.known?(timezone) do
      timezone
    else
      _unknown -> Timezone.utc()
    end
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
