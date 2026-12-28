defmodule Yabet.Bingo.SubmissionNotifier do
  @moduledoc """
  Tells open admin pages that the submissions have changed.

  An Ash notifier, so it fires once the transaction has committed and nobody
  reloads a queue that does not have the new row in it yet. The message carries
  no data; whoever receives it reads again.
  """

  use Ash.Notifier

  @topic "submissions"

  @doc "Subscribes the caller to `:submissions_changed` messages."
  @spec subscribe() :: :ok | {:error, term()}
  def subscribe, do: Phoenix.PubSub.subscribe(Yabet.PubSub, @topic)

  @impl Ash.Notifier
  def notify(%Ash.Notifier.Notification{}) do
    Phoenix.PubSub.broadcast(Yabet.PubSub, @topic, :submissions_changed)
  end
end
