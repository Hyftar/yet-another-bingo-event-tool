defmodule Yabet.Osrs.ImageStore do
  @moduledoc """
  Item icons, from our own copy whenever there is one.

  An icon is downloaded from the wiki the first time it is asked for and kept in
  `Yabet.Osrs.ItemImage`. Boards use a few dozen of the wiki's thousands, so nothing
  fetches them ahead of time.

  The wiki can redraw an icon without renaming it. A copy that has got old is still
  handed out, so that nobody waits, and `Yabet.Workers.RefreshItemImageWorker` replaces
  it in the background. If the wiki is down by then, the old copy stays.

  Names reach this from a public URL, which must not be a way to have us fetch anything
  on the wiki, or the same thing over and over. So only files that belong to an item are
  downloaded, and one that could not be is left alone for a few minutes.
  """

  alias Yabet.Osrs
  alias Yabet.Osrs.Wiki
  alias Yabet.Workers.RefreshItemImageWorker

  require Ash.Query

  @max_age_days 30
  @retry_after_seconds 300

  @type error ::
          :unknown_image | :failed_recently | :busy | :not_a_png | Wiki.error() | Exception.t()

  @doc "The PNG with this file name, as `Yabet.Osrs.Item` has it in `image`."
  @spec fetch(String.t()) :: {:ok, binary()} | {:error, error()}
  def fetch(file_name) do
    with :ok <- check_name(file_name),
         {:ok, image} <- Osrs.get_item_image(file_name) do
      hand_out(image, file_name)
    end
  end

  @doc "Downloads an icon from the wiki, over any copy there already is."
  @spec download(String.t()) :: {:ok, binary()} | {:error, error()}
  def download(file_name) do
    with {:ok, data} <- Wiki.image(file_name),
         :ok <- check_png(data),
         attrs = %{file_name: file_name, data: data, fetched_at: DateTime.utc_now()},
         {:ok, _image} <- Osrs.save_item_image(attrs) do
      {:ok, data}
    else
      # Never got as far as asking, which says nothing about the icon.
      {:error, :busy} ->
        {:error, :busy}

      {:error, reason} ->
        Osrs.save_item_image_failure(%{file_name: file_name, failed_at: DateTime.utc_now()})
        {:error, reason}
    end
  end

  defp hand_out(%{data: data} = image, file_name) when is_binary(data) do
    if older?(image.fetched_at, @max_age_days, :day),
      do: RefreshItemImageWorker.enqueue(file_name)

    {:ok, data}
  end

  defp hand_out(missing, file_name) do
    cond do
      missing && not older?(missing.failed_at, @retry_after_seconds, :second) ->
        {:error, :failed_recently}

      known?(file_name) ->
        download(file_name)

      true ->
        {:error, :unknown_image}
    end
  end

  # Ash trims what it looks up, so a padded name would find the row of another. Postgres
  # cannot hold a null byte, and no file has a line break in its name.
  defp check_name(file_name) do
    if String.valid?(file_name) and file_name != "" and String.trim(file_name) == file_name and
         not String.match?(file_name, ~r/[[:cntrl:]]/u),
       do: :ok,
       else: {:error, :unknown_image}
  end

  defp known?(file_name) do
    Osrs.Item |> Ash.Query.filter(image == ^file_name) |> Ash.exists?()
  end

  defp older?(at, amount, unit), do: DateTime.diff(DateTime.utc_now(), at, unit) >= amount

  # Every icon the wiki has is one. Checked because it is served from our own origin,
  # and because an error page must not be kept as if it were the icon.
  defp check_png(<<0x89, "PNG\r\n", 0x1A, "\n", _rest::binary>>), do: :ok
  defp check_png(_other), do: {:error, :not_a_png}
end
