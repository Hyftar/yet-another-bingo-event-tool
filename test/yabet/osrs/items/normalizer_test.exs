defmodule Yabet.Osrs.Items.NormalizerTest do
  use ExUnit.Case, async: true

  alias Yabet.Osrs.Items.Normalizer

  # Shaped like Bucket's answers: a true boolean is an empty string, a false one
  # is not there at all.
  defp row(attrs), do: Map.merge(%{"item_name" => "Coins", "default_version" => ""}, attrs)

  defp run(rows, opts \\ []) do
    Normalizer.run(%{
      rows: rows,
      excluded_rows: opts[:excluded] || [],
      collection_log: opts[:log] || []
    })
  end

  test "reads flags from whether the key is there" do
    assert [item] =
             run([row(%{"item_id" => ["1"], "tradeable" => "", "image" => ["File:Coins 1.png"]})])

    assert %{game_id: 1, tradeable: true, members: false, obtainable: true} = item
    assert item.image == "Coins 1.png"
  end

  test "gives each id its own item and ignores the ones that are not real" do
    ids = ["1", "2", "hist3", "beta4", "N/A"]

    assert [%{game_id: 1}, %{game_id: 2}] = run([row(%{"item_id" => ids})])
    assert run([row(%{})]) == []
  end

  test "keeps the leading version when an id is listed twice" do
    minor = %{"item_name" => "Minor", "item_id" => ["1"]}

    assert [%{name: "Coins"}] = run([minor, row(%{"item_id" => ["1"]})])
  end

  test "makes the same choice whatever order the wiki answers in" do
    rows = for name <- ["A", "B", "C"], do: row(%{"item_name" => name, "item_id" => ["1"]})

    assert run(rows) == run(Enum.reverse(rows))
  end

  test "marks removed and excluded items as not obtainable" do
    rows = [
      row(%{"item_id" => ["1"], "removal_date" => "7 August 2006"}),
      row(%{"item_id" => ["2"]}),
      row(%{"item_id" => ["3"]}),
      row(%{"item_id" => ["4"], "page_name_sub" => "Dart (unobtainable item)"})
    ]

    items = run(rows, excluded: [%{"item_id" => ["2"]}])

    assert Enum.map(items, & &1.obtainable) == [false, false, true, false]
  end

  test "trusts the collection log over an exclusion" do
    log = [%{"id" => 1, "name" => "Coins", "tabs" => ["Miscellaneous"]}]

    assert [%{collection_log: true, obtainable: true, collection_log_tabs: ["Miscellaneous"]}] =
             run([row(%{"item_id" => ["1"]})], excluded: [%{"item_id" => ["1"]}], log: log)
  end

  test "falls back to the name for a log entry whose id is only used by the log" do
    log = [%{"id" => 25_627, "name" => "Coal bag", "tabs" => ["Motherlode Mine"]}]

    rows = [
      row(%{"item_name" => "Coal bag", "item_id" => ["12019"]}),
      %{"item_name" => "Coal bag", "item_id" => ["24480"], "version_anchor" => "Open"}
    ]

    assert [%{collection_log: true}, %{collection_log: false}] = run(rows, log: log)
  end
end
