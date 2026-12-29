defmodule Yabet.Bingo.Validations.BoardUpdateSchedule do
  @moduledoc """
  Refuses a changed schedule that `Yabet.Bingo.BoardUpdateSchedule` could not follow:
  an unreadable cron expression, one that would flood the channel, or a timezone that
  does not exist.
  """

  use Ash.Resource.Validation

  alias Yabet.Cron
  alias Yabet.Timezone

  @impl Ash.Resource.Validation
  def validate(changeset, _opts, _context) do
    with :ok <- check_cron(changeset.attributes[:board_updates_cron]) do
      check_timezone(changeset.attributes[:board_updates_timezone])
    end
  end

  # The new values are always at hand, so there is nothing to ask the database.
  @impl Ash.Resource.Validation
  def atomic(changeset, opts, context), do: validate(changeset, opts, context)

  defp check_cron(nil), do: :ok

  defp check_cron(text) do
    case Cron.parse(text) do
      {:ok, _cron} ->
        :ok

      {:error, :too_often} ->
        {:error, field: :board_updates_cron, message: "must not run more than once an hour"}

      {:error, :invalid} ->
        {:error,
         field: :board_updates_cron, message: "must be a cron expression, like 0 20 * * *"}
    end
  end

  defp check_timezone(nil), do: :ok

  defp check_timezone(timezone) do
    if Timezone.known?(timezone) do
      :ok
    else
      {:error, field: :board_updates_timezone, message: "is not a known timezone"}
    end
  end
end
