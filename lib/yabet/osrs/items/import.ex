defmodule Yabet.Osrs.Items.Import do
  @moduledoc """
  Brings `Yabet.Osrs.Item` up to date with the OSRS Wiki.

  Run it when a game update adds something a board needs:

      direnv exec . mix yabet.import_items

  Everything is fetched before anything is written, so a wiki outage halfway
  through leaves the table as it was. Only new and changed items are written,
  and re-running is harmless.

  Items the wiki no longer lists are kept: a goal on an old board may still point
  at one.
  """

  alias Yabet.Osrs.Item
  alias Yabet.Osrs.Items.Normalizer
  alias Yabet.Osrs.Wiki

  # Wiki categories whose items cannot be obtained by playing the main game.
  @excluded_categories [
    "Discontinued content",
    "Unobtainable items",
    "Beta items",
    "Deadman seasonal items",
    "Jagex moderator items",
    "Interface items",
    "Items used in animations",
    # Free copies of real gear that only exist inside the minigame.
    "Last Man Standing in-game items"
  ]

  # The wiki lists some sixteen thousand. An answer far short of that is a broken
  # answer, and must not be mistaken for a small game update.
  @fewest_plausible 1_000

  @type result :: %{
          total: non_neg_integer(),
          created: [String.t()],
          updated: non_neg_integer()
        }

  @doc """
  Runs the import.

  `:minimum` lowers the plausibility check, for tests that serve a handful of rows.
  """
  @spec run(keyword()) :: {:ok, result()} | {:error, term()}
  def run(opts \\ []) do
    minimum = Keyword.get(opts, :minimum, @fewest_plausible)

    with {:ok, rows} <- Wiki.item_rows(),
         {:ok, excluded_rows} <- excluded_rows(),
         {:ok, collection_log} <- Wiki.collection_log(),
         items =
           Normalizer.run(%{
             rows: rows,
             excluded_rows: excluded_rows,
             collection_log: collection_log
           }),
         :ok <- check_plausible(items, minimum) do
      write(items)
    end
  end

  defp excluded_rows do
    Enum.reduce_while(@excluded_categories, {:ok, []}, fn category, {:ok, rows} ->
      case Wiki.item_rows_in_category(category) do
        {:ok, more} -> {:cont, {:ok, more ++ rows}}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  defp check_plausible(items, minimum) do
    count = length(items)
    if count >= minimum, do: :ok, else: {:error, {:too_few_items, count}}
  end

  defp write(items) do
    existing = Item |> Ash.read!() |> Map.new(&{&1.game_id, &1})

    {created, known} = Enum.split_with(items, &(not Map.has_key?(existing, &1.game_id)))
    updated = Enum.reject(known, &same?(&1, existing[&1.game_id]))

    case upsert(created ++ updated) do
      :ok ->
        {:ok,
         %{
           total: length(items),
           created: Enum.map(created, & &1.name),
           updated: length(updated)
         }}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp same?(attrs, item),
    do: Enum.all?(attrs, fn {key, value} -> Map.get(item, key) == value end)

  defp upsert([]), do: :ok

  defp upsert(items) do
    case Ash.bulk_create(items, Item, :import,
           batch_size: 1_000,
           transaction: :all,
           stop_on_error?: true,
           return_errors?: true
         ) do
      %Ash.BulkResult{status: :success} -> :ok
      %Ash.BulkResult{errors: errors} -> {:error, errors}
    end
  end
end
