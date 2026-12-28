defmodule Yabet.Workers.AnnounceRegistrationWorker do
  @moduledoc """
  Posts an event's "registration is open" announcement to Discord.

  Enqueued by `Yabet.Bingo.Event`'s `:open_registration` action rather than sent
  inline, so opening an event is a database write that either happened or did
  not, and the Discord post retries on its own if Discord is having a bad day.

  Anything that cannot come good on a retry -- a deleted or ended event, one put
  back to draft, no channel
  configured, no bot token -- is cancelled rather than failed.
  """

  use Oban.Worker, queue: :default, max_attempts: 5

  alias Yabet.Bingo.Event
  alias Yabet.Discord.Announcer

  require Logger

  @doc """
  Queues the announcement for `event`.

  The one place that knows what these jobs are keyed on, so the `:open_registration`
  action and the admin page's "post it again" button cannot drift apart on it.
  """
  @spec enqueue(Event.t()) :: {:ok, Oban.Job.t()} | {:error, term()}
  def enqueue(%Event{id: id}) do
    %{event_id: id}
    |> new()
    |> Oban.insert()
  end

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"event_id" => event_id}}) do
    case Yabet.Bingo.get_event(event_id, load: [:ended?]) do
      {:ok, %{ended?: true}} -> {:cancel, :event_ended}
      {:ok, %{status: :draft}} -> {:cancel, :registration_not_open}
      {:ok, event} -> announce(event)
      {:error, _not_found} -> {:cancel, {:event_not_found, event_id}}
    end
  end

  def perform(%Oban.Job{}), do: {:cancel, {:missing_arg, "event_id"}}

  defp announce(event) do
    case Announcer.registration_open(event) do
      {:ok, _message} ->
        :ok

      {:error, :discord_disabled} ->
        Logger.info("skipping registration announcement for #{event.id}: no bot token configured")

        {:cancel, :discord_disabled}

      {:error, {:missing_channel, _} = reason} ->
        {:cancel, reason}

      {:error, reason} ->
        {:error, reason}
    end
  end
end
