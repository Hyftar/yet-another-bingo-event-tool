defmodule YabetWeb.EventLive.BoardLayout do
  @moduledoc """
  Rearranging the tiles of the board on `YabetWeb.EventLive.Show`.

  Part of that LiveView rather than one of its own: `attach/1` hooks into its events.
  Every change is saved as it is made, and can be undone until the page is left.
  """

  use Gettext, backend: YabetWeb.Gettext

  import Phoenix.Component, only: [assign: 2, assign: 3, update: 3]
  import Phoenix.LiveView, only: [attach_hook: 4, put_flash: 3]

  alias Yabet.Bingo.ArrangeTiles
  alias Yabet.Bingo.Scoreboard

  @doc "Sets it up. To be called from `mount/3`."
  def attach(socket) do
    socket
    |> assign(arranging?: false, layout_undo: [])
    |> attach_hook(:board_layout, :handle_event, &handle_event/3)
  end

  defp handle_event("toggle-layout", _params, socket) do
    socket |> update(:arranging?, &(not &1)) |> halt()
  end

  defp handle_event("swap-tiles", %{"id" => id, "with" => other_id}, socket) do
    socket.assigns.scoreboard.board.id
    |> ArrangeTiles.swap(id, other_id, opts(socket))
    |> arranged(socket)
  end

  defp handle_event("shuffle-tiles", _params, socket) do
    socket.assigns.scoreboard.board.id
    |> ArrangeTiles.shuffle(opts(socket))
    |> arranged(socket)
  end

  # One that is refused is dropped: the tiles have been moved again since, so there
  # is no going back to it.
  defp handle_event("undo-layout", _params, %{assigns: %{layout_undo: [latest | rest]}} = socket) do
    result = ArrangeTiles.undo(latest, opts(socket))
    socket = socket |> assign(:layout_undo, rest) |> load()

    case result do
      :ok ->
        socket

      {:error, _reason} ->
        put_flash(
          socket,
          :error,
          dgettext("board", "That could not be undone: the board has changed since.")
        )
    end
    |> halt()
  end

  defp handle_event("undo-layout", _params, socket), do: halt(socket)
  defp handle_event(_other, _params, socket), do: {:cont, socket}

  defp arranged({:ok, %{moves: moves}}, socket) when moves == %{}, do: socket |> load() |> halt()

  defp arranged({:ok, arrangement}, socket) do
    socket |> update(:layout_undo, &[arrangement | &1]) |> load() |> halt()
  end

  defp arranged({:error, _reason}, socket) do
    socket
    |> load()
    |> put_flash(:error, dgettext("board", "Those tiles could not be moved."))
    |> halt()
  end

  defp load(socket) do
    assign(socket, :scoreboard, Scoreboard.build(socket.assigns.event.id, opts(socket)))
  end

  defp opts(socket), do: [actor: socket.assigns.current_user]
  defp halt(socket), do: {:halt, socket}
end
