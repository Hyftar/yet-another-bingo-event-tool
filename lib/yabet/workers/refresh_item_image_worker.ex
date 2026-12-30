defmodule Yabet.Workers.RefreshItemImageWorker do
  @moduledoc """
  Downloads an item's icon again, once our copy of it has got old.

  Queued by `Yabet.Osrs.ImageStore` whenever an old one is shown. Unique for a day
  whatever came of it, so that an icon the wiki no longer has is asked for once a day
  and not on every page view.
  """

  use Oban.Worker,
    queue: :default,
    max_attempts: 3,
    unique: [period: {1, :day}, states: :all]

  alias Yabet.Osrs.ImageStore

  @spec enqueue(String.t()) :: {:ok, Oban.Job.t()} | {:error, term()}
  def enqueue(file_name), do: %{file_name: file_name} |> new() |> Oban.insert()

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"file_name" => file_name}}) do
    case ImageStore.download(file_name) do
      {:ok, _data} -> :ok
      {:error, {:unexpected_status, 404}} -> {:cancel, :not_on_the_wiki}
      {:error, reason} -> {:error, reason}
    end
  end
end
