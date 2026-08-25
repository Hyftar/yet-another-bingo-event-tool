defmodule Yabet.Bingo.Changes.AnnounceRegistration do
  @moduledoc """
  Enqueues the "registration is open" announcement once the event is open.

  Inserted in an `after_action`, so it runs inside the same transaction as the
  status change: an update that rolls back leaves no job behind, and a job that
  cannot be inserted rolls the update back. Sending the message itself is
  `Yabet.Workers.AnnounceRegistrationWorker`'s problem, which is the point --
  posting to Discord is a network call and has no business deciding whether an
  event opened.
  """

  use Ash.Resource.Change

  alias Yabet.Workers.AnnounceRegistrationWorker

  @impl Ash.Resource.Change
  def change(changeset, _opts, _context) do
    Ash.Changeset.after_action(changeset, fn _changeset, event ->
      %{event_id: event.id}
      |> AnnounceRegistrationWorker.new()
      |> Oban.insert()
      |> case do
        {:ok, _job} -> {:ok, event}
        {:error, reason} -> {:error, reason}
      end
    end)
  end
end
