defmodule Yabet.Bingo.BoardNotifier do
  @moduledoc """
  Tells open public boards that something on a board, or counting towards one, has
  changed.

  Like `Yabet.Bingo.SubmissionNotifier`, it fires after the commit and does not say
  what changed. It does say what it is about, by whichever id the changed record has
  at hand: a goal only knows its tile, and looking its event up here would cost a
  query for each of the many records that shuffling or resizing a board touches.

  One change can send dozens of messages, so whoever receives them should wait a
  moment before reading again.
  """

  use Ash.Notifier

  alias Yabet.Bingo.Event
  alias Yabet.Bingo.Scoreboard

  @topic "boards"

  @typedoc "What a change is about."
  @type subject ::
          {:event, Ash.UUID.t()} | {:board, Ash.UUID.t()} | {:tile, Ash.UUID.t()}

  @doc "Subscribes the caller to `{:board_changed, subject}` messages, about every event."
  @spec subscribe() :: :ok | {:error, term()}
  def subscribe, do: Phoenix.PubSub.subscribe(Yabet.PubSub, @topic)

  @doc "Whether a change is about this event, or about the board of it that is on screen."
  @spec concerns?(subject(), Ash.UUID.t(), Scoreboard.t() | nil) :: boolean()
  def concerns?({:event, id}, event_id, _scoreboard), do: id == event_id
  def concerns?(_subject, _event_id, nil), do: false
  def concerns?({:board, id}, _event_id, scoreboard), do: id == scoreboard.board.id

  def concerns?({:tile, id}, _event_id, scoreboard) do
    Enum.any?(scoreboard.board.tiles, &(&1.id == id))
  end

  @impl Ash.Notifier
  def notify(%Ash.Notifier.Notification{resource: resource, data: data}) do
    Phoenix.PubSub.broadcast(Yabet.PubSub, @topic, {:board_changed, subject(resource, data)})
  end

  defp subject(Event, %{id: id}), do: {:event, id}
  defp subject(_resource, %{event_id: id}), do: {:event, id}
  defp subject(_resource, %{board_id: id}), do: {:board, id}
  defp subject(_resource, %{tile_id: id}), do: {:tile, id}
end
