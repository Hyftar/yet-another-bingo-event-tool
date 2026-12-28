defmodule Yabet.Bingo.Changes.StoreScreenshot do
  @moduledoc "Saves the `:image` argument beside the submission, and its fingerprint on it."

  use Ash.Resource.Change

  @impl Ash.Resource.Change
  def change(changeset, _opts, context) do
    case Ash.Changeset.fetch_argument(changeset, :image) do
      {:ok, %{data: data, content_type: content_type}} ->
        changeset
        |> Ash.Changeset.force_change_attribute(:screenshot_sha256, fingerprint(data))
        |> Ash.Changeset.after_action(fn _changeset, submission ->
          store(submission, data, content_type, Ash.Context.to_opts(context))
        end)

      _missing ->
        Ash.Changeset.add_error(changeset, field: :image, message: "is required")
    end
  end

  defp store(submission, data, content_type, opts) do
    Yabet.Bingo.SubmissionScreenshot
    |> Ash.Changeset.for_create(
      :create,
      %{submission_id: submission.id, data: data, content_type: content_type},
      opts
    )
    |> Ash.create()
    |> case do
      {:ok, _screenshot} -> {:ok, submission}
      {:error, reason} -> {:error, reason}
    end
  end

  defp fingerprint(data), do: :sha256 |> :crypto.hash(data) |> Base.encode16(case: :lower)
end
