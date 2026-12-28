defmodule Yabet.Osrs.Items.ImportTest do
  use Yabet.DataCase, async: true

  alias Yabet.Osrs
  alias Yabet.Osrs.Item
  alias Yabet.Osrs.Items.Import
  alias Yabet.Osrs.Wiki

  import Yabet.Fixtures

  @whip %{
    "item_name" => "Abyssal whip",
    "item_id" => ["4151"],
    "default_version" => "",
    "tradeable" => "",
    "is_members_only" => "",
    # A few image names on the wiki really do start with a space.
    "image" => ["File: Abyssal whip.png"]
  }
  @log [%{"id" => 4151, "name" => "Abyssal whip", "tabs" => ["Slayer"]}]

  defp stub_wiki(rows, opts \\ []) do
    Req.Test.stub(Wiki, fn conn ->
      conn = Plug.Conn.fetch_query_params(conn)

      case conn.query_params do
        # Served as text, as the wiki does.
        %{"action" => "raw"} -> Req.Test.text(conn, Jason.encode!(@log))
        %{"query" => query} -> bucket(conn, query, rows, opts[:excluded] || [])
      end
    end)
  end

  defp bucket(conn, query, rows, excluded) do
    rows = if query =~ "Category:", do: excluded, else: rows
    Req.Test.json(conn, %{"bucket" => rows})
  end

  test "creates items, then only touches what changed" do
    stub_wiki([@whip])
    assert {:ok, %{created: ["Abyssal whip"], updated: 0}} = Import.run(minimum: 1)

    assert {:ok, %{created: [], updated: 0}} = Import.run(minimum: 1)

    stub_wiki([Map.put(@whip, "examine", "A weapon from the abyss.")])
    assert {:ok, %{created: [], updated: 1}} = Import.run(minimum: 1)

    assert [item] = Ash.read!(Item)
    assert %{collection_log: true, tradeable: true, members: true, obtainable: true} = item
    assert item.examine == "A weapon from the abyss."
  end

  test "reads every page" do
    page = for id <- 1..5_000, do: %{"item_name" => "Item #{id}", "item_id" => ["#{id}"]}

    Req.Test.stub(Wiki, fn conn ->
      conn = Plug.Conn.fetch_query_params(conn)
      query = conn.query_params["query"] || ""

      cond do
        query =~ "Category:" -> Req.Test.json(conn, %{"bucket" => []})
        query =~ "offset(0)" -> Req.Test.json(conn, %{"bucket" => page})
        query =~ "offset(5000)" -> Req.Test.json(conn, %{"bucket" => [@whip]})
        true -> Req.Test.text(conn, "[]")
      end
    end)

    # The whip's id is in the first page too, so the total does not move.
    assert {:ok, rows} = Wiki.item_rows()
    assert length(rows) == 5_001
  end

  test "writes nothing when the wiki complains or comes back nearly empty" do
    stub_wiki([@whip])
    assert {:error, {:too_few_items, 1}} = Import.run()

    Req.Test.stub(Wiki, &Req.Test.json(&1, %{"error" => "Invalid field name"}))
    assert {:error, {:wiki_error, _message}} = Import.run(minimum: 1)

    Req.Test.stub(Wiki, &Plug.Conn.send_resp(&1, 503, ""))
    assert {:error, {:unexpected_status, 503}} = Import.run(minimum: 1)

    assert Ash.read!(Item) == []
  end

  describe "searching" do
    setup do
      item(%{name: "Volcanic abyssal whip", tradeable: false})
      item(%{name: "Abyssal whip", tradeable: true, collection_log: true, members: true})
      item(%{name: "Abyssal whip (beta)", obtainable: false})
      :ok
    end

    defp names(query, filters \\ %{}) do
      query |> Osrs.search_items!(filters) |> Enum.map(& &1.name)
    end

    test "ignores case, puts the closest name first and leaves out the unobtainable" do
      assert names("WHIP") == ["Abyssal whip", "Volcanic abyssal whip"]
    end

    test "narrows by tag" do
      assert names("whip", %{collection_log_only: true}) == ["Abyssal whip"]
      assert names("whip", %{tradeable_only: true}) == ["Abyssal whip"]
      assert names("whip", %{free_to_play_only: true}) == ["Volcanic abyssal whip"]
      assert "Abyssal whip (beta)" in names("whip", %{obtainable_only: false})
    end

    test "takes wildcards literally" do
      assert names("%") == []
    end
  end
end
