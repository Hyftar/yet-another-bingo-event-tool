defmodule Yabet.Bingo.RosterNotifier do
  @moduledoc """
  Tells open admin pages that the teams of an event have changed, or the players on
  them or their stats.

  Like `Yabet.Bingo.SubmissionNotifier`, it fires after the commit and says nothing
  about what changed. Balancing an event sends one message per player, so whoever
  receives them should wait for the last before reading again.
  """

  use Ash.Notifier

  require Ash.Query

  @doc "Subscribes the caller to `:roster_changed` messages about an event."
  @spec subscribe(Ash.UUID.t()) :: :ok | {:error, term()}
  def subscribe(event_id), do: Phoenix.PubSub.subscribe(Yabet.PubSub, topic(event_id))

  @doc "For changes made outside the resources of an event, such as new stats."
  @spec broadcast(Ash.UUID.t()) :: :ok | {:error, term()}
  def broadcast(event_id) do
    Phoenix.PubSub.broadcast(Yabet.PubSub, topic(event_id), :roster_changed)
  end

  @doc "Tells every event an OSRS account plays in that its stats are new."
  @spec broadcast_account(Ash.UUID.t()) :: :ok
  def broadcast_account(osrs_account_id) do
    Yabet.Bingo.ParticipantAccount
    |> Ash.Query.filter(osrs_account_id == ^osrs_account_id)
    |> Ash.read!()
    |> Enum.each(&broadcast(&1.event_id))
  end

  @impl Ash.Notifier
  def notify(%Ash.Notifier.Notification{data: %{event_id: event_id}}), do: broadcast(event_id)

  defp topic(event_id), do: "roster:#{event_id}"
end
