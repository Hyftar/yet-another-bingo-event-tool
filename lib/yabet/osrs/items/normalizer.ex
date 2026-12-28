defmodule Yabet.Osrs.Items.Normalizer do
  @moduledoc """
  Turns wiki rows into attributes for `Yabet.Osrs.Item`.

  Pure, so the judgement calls can be tested without a wiki. There are three:

    * **Booleans are present or absent.** Bucket sends `""` for true and leaves
      the key out for false.
    * **Only numeric ids are real.** The wiki files items that left the game
      before their id was recorded under `hist...`, and beta ones under
      `beta...`. No player can have either.
    * **The collection log beats the exclusion categories.** They are set by hand
      and per page, and at least one collection log item sits in "Unobtainable
      items". Being in the log is proof that it can be obtained.
  """

  @type sources :: %{
          rows: [map()],
          excluded_rows: [map()],
          collection_log: [map()]
        }

  @spec run(sources()) :: [map()]
  def run(%{rows: rows, excluded_rows: excluded_rows, collection_log: collection_log}) do
    excluded = excluded_rows |> Enum.flat_map(&game_ids/1) |> MapSet.new()

    rows
    |> Enum.flat_map(&to_items(&1, excluded))
    |> one_per_game_id()
    |> tag_collection_log(collection_log)
  end

  defp to_items(%{"item_name" => name} = row, excluded) when is_binary(name) do
    for game_id <- game_ids(row) do
      %{
        game_id: game_id,
        name: String.trim(name),
        variant: present(row["version_anchor"]),
        default_variant: Map.has_key?(row, "default_version"),
        examine: present(row["examine"]),
        image: image(row["image"]),
        members: Map.has_key?(row, "is_members_only"),
        tradeable: Map.has_key?(row, "tradeable"),
        collection_log: false,
        collection_log_tabs: [],
        obtainable: obtainable?(row) and game_id not in excluded
      }
    end
  end

  defp to_items(_unnamed, _excluded), do: []

  # Unused copies of an item get a page of their own, named for what they are but
  # not always put in a category that says so.
  defp obtainable?(row) do
    is_nil(present(row["removal_date"])) and
      not String.contains?(row["page_name_sub"] || "", "(unobtainable item)")
  end

  defp game_ids(row) do
    for raw <- List.wrap(row["item_id"]), {id, ""} <- [Integer.parse(raw)], do: id
  end

  # A handful of ids are listed on more than one page or version. The leading
  # version of a page is the better description of the item; past that, any fixed
  # order will do, as long as re-importing picks the same one again.
  defp one_per_game_id(items) do
    items
    |> Enum.sort_by(&{&1.game_id, not &1.default_variant, &1})
    |> Enum.dedup_by(& &1.game_id)
  end

  # The log mostly uses the item's own id, but some entries -- Coal bag, Unsired --
  # have an id that exists only inside the log interface. Those match on name.
  defp tag_collection_log(items, entries) do
    known = MapSet.new(items, & &1.game_id)
    {by_id, by_name} = Enum.split_with(entries, &(&1["id"] in known))
    by_id = Map.new(by_id, &{&1["id"], &1["tabs"] || []})
    by_name = Map.new(by_name, &{&1["name"], &1["tabs"] || []})

    Enum.map(items, fn item ->
      case tabs(item, by_id, by_name) do
        nil ->
          item

        tabs ->
          %{item | collection_log: true, collection_log_tabs: tabs, obtainable: true}
      end
    end)
  end

  defp tabs(item, by_id, by_name) do
    case Map.fetch(by_id, item.game_id) do
      {:ok, tabs} -> tabs
      :error -> if item.default_variant, do: Map.get(by_name, item.name)
    end
  end

  defp image([first | _rest]), do: image(first)
  defp image("File:" <> file_name), do: present(file_name)
  defp image(_none), do: nil

  # Trimmed because Ash trims on the way in: a stray space, which a few image
  # names have, would otherwise look like a change on every import.
  defp present(value) when is_binary(value) do
    case String.trim(value) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp present(_missing), do: nil
end
