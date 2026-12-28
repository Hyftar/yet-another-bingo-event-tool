defmodule YabetWeb.EventLive.New do
  @moduledoc """
  Creating an event.

  It starts as a draft: nothing is announced and nobody can register until an
  admin opens registration from the event's own page.
  """

  use YabetWeb, :live_view

  alias Yabet.Bingo.Event
  alias YabetWeb.EventParams

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    form = AshPhoenix.Form.for_create(Event, :plan, actor: socket.assigns.current_user)

    socket
    |> assign(page_title: dgettext("events", "New event"), form: to_form(form))
    |> wrap(:ok)
  end

  @impl Phoenix.LiveView
  def handle_event("validate", %{"form" => params}, socket) do
    params = EventParams.clean(params, socket.assigns.timezone)

    socket
    |> assign(:form, AshPhoenix.Form.validate(socket.assigns.form, params))
    |> wrap(:noreply)
  end

  def handle_event("save", %{"form" => params}, socket) do
    params = EventParams.clean(params, socket.assigns.timezone)

    case AshPhoenix.Form.submit(socket.assigns.form, params: params) do
      {:ok, event} ->
        socket
        |> put_flash(
          :info,
          dgettext("events", "Event created as a draft. Open registration when it is ready.")
        )
        |> push_navigate(to: ~p"/app/events/#{event.id}")
        |> wrap(:noreply)

      {:error, form} ->
        socket |> assign(:form, form) |> wrap(:noreply)
    end
  end

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <Layouts.Admin.shell flash={@flash} current_user={@current_user} active={:events}>
      <div class="mx-auto max-w-3xl space-y-4">
        <div class="space-y-2">
          <.link navigate={~p"/app"} class="inline-flex items-center gap-1 text-sm link link-hover">
            <.icon name="hero-arrow-left" class="size-4" /> {dgettext("events", "Dashboard")}
          </.link>
          <.header>
            {dgettext("events", "New event")}
            <:subtitle>
              {dgettext("events", "Everything here can be changed later under Settings.")}
            </:subtitle>
          </.header>
        </div>

        <div class="card border border-base-300 bg-base-100">
          <div class="card-body">
            <.form for={@form} id="new-event" phx-change="validate" phx-submit="save">
              <.event_fields form={@form} timezone={@timezone} />
              <div class="mt-4">
                <.button variant="primary" phx-disable-with={dgettext("events", "Creating...")}>
                  {dgettext("events", "Create event")}
                </.button>
              </div>
            </.form>
          </div>
        </div>
      </div>
    </Layouts.Admin.shell>
    """
  end
end
