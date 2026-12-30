defmodule YabetWeb.EventLive.Competition do
  @moduledoc """
  Creating and deleting the Wise Old Man competition, on the settings tab of
  `YabetWeb.EventLive.Show`.

  Hooks into that LiveView like `YabetWeb.EventLive.Teams`. What comes of a creation is
  saved on the event, which the page reads again once the job is done.
  """

  use Gettext, backend: YabetWeb.Gettext

  import Phoenix.LiveView, only: [attach_hook: 4, put_flash: 3]

  alias Yabet.Bingo.CompetitionProblem
  alias Yabet.Bingo.EventCompetition
  alias Yabet.Bingo.RosterNotifier
  alias YabetWeb.CompetitionCopy

  @doc "Sets it up. To be called from `mount/3`, once the event is assigned."
  def attach(socket), do: attach_hook(socket, :competition, :handle_event, &handle_event/3)

  defp handle_event("create-competition", _params, socket) do
    case EventCompetition.enqueue(socket.assigns.event, opts(socket)) do
      :ok ->
        put_flash(
          socket,
          :info,
          dgettext("events", "Creating the competition. Its ID is filled in once it is there.")
        )

      # Somebody else was first, which reading the event again shows.
      {:error, :has_competition} ->
        refresh(socket)

      {:error, reason} ->
        put_flash(socket, :error, explain(reason, :no_group))
    end
    |> halt()
  end

  defp handle_event("delete-competition", _params, socket) do
    case EventCompetition.delete(socket.assigns.event, opts(socket)) do
      {:ok, _event} ->
        put_flash(socket, :info, dgettext("events", "Deleted the competition from Wise Old Man."))

      {:error, :not_ours} ->
        socket

      {:error, reason} ->
        put_flash(
          socket,
          :error,
          dgettext("events", "The competition was not deleted.") <>
            " " <> explain(reason, :gone)
        )
    end
    |> refresh()
    |> halt()
  end

  defp handle_event(_other, _params, socket), do: {:cont, socket}

  # Whoever else has the event open is to see it too.
  defp refresh(socket) do
    RosterNotifier.broadcast(socket.assigns.event.id)
    socket
  end

  defp explain(reason, not_found) do
    reason |> CompetitionProblem.new(not_found) |> CompetitionCopy.explain()
  end

  defp opts(socket), do: [actor: socket.assigns.current_user]
  defp halt(socket), do: {:halt, socket}
end
