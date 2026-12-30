defmodule Yabet.Osrs.Wiki do
  @moduledoc """
  Reads item data from the [OSRS Wiki](https://oldschool.runescape.wiki).

  The wiki is the only source that knows all four things a board needs to filter
  on, so everything comes from here:

    * the `infobox_item` [Bucket](https://meta.weirdgloop.org/w/Extension:Bucket),
      one row per item version, for names, ids, members and tradeable flags
    * its page categories, for what cannot be obtained in the main game
    * `Module:Collection log/data.json`, the list behind the wiki's own
      collection log page

  ## Configuration

      config :yabet, Yabet.Osrs.Wiki,
        base_url: "https://oldschool.runescape.wiki",
        user_agent: "..."

  The wiki blocks generic HTTP client agents, so `user_agent` has to say what is
  calling.
  """

  @page_size 5_000

  @fields ~w(page_name_sub item_name item_id is_members_only tradeable image examine
             removal_date version_anchor default_version)

  @collection_log_page "Module:Collection log/data.json"

  @images_at_once 4
  @image_patience :timer.seconds(5)

  @type error ::
          {:wiki_error, String.t()}
          | {:unexpected_status, pos_integer()}
          | {:unexpected_body, term()}
          | {:transport, term()}

  @doc "Every item version the wiki has an infobox for."
  @spec item_rows() :: {:ok, [map()]} | {:error, error()}
  def item_rows, do: all_rows("")

  @doc "The item versions on pages in `category`."
  @spec item_rows_in_category(String.t()) :: {:ok, [map()]} | {:error, error()}
  def item_rows_in_category(category), do: all_rows(".where('Category:#{category}')")

  @doc "The collection log, as `%{\"id\" => id, \"name\" => name, \"tabs\" => tabs}` entries."
  @spec collection_log() :: {:ok, [map()]} | {:error, error()}
  def collection_log do
    with {:ok, body} <- get("/", title: @collection_log_page, action: "raw"),
         {:ok, entries} when is_list(entries) <- decode(body) do
      {:ok, entries}
    else
      {:ok, other} -> {:error, {:unexpected_body, other}}
      {:error, reason} -> {:error, reason}
    end
  end

  @doc "Where the wiki serves an item's icon from."
  @spec image_url(String.t()) :: String.t()
  def image_url(file_name) do
    path = file_name |> String.replace(" ", "_") |> URI.encode(&URI.char_unreserved?/1)

    config(:base_url, "https://oldschool.runescape.wiki") <> "/images/" <> path
  end

  @doc """
  Downloads an item's icon.

  Gives up much sooner than the rest of this module: somebody is waiting for it. No more
  than a few are downloaded at once, whoever is asking, and `:busy` means that the turn of
  this one never came.
  """
  @spec image(String.t()) :: {:ok, binary()} | {:error, error() | :busy}
  def image(file_name) do
    get(image_url(file_name), [],
      receive_timeout: @image_patience,
      finch: [
        size: @images_at_once,
        count: 1,
        pool_timeout: @image_patience,
        conn_opts: [transport_opts: [timeout: @image_patience]]
      ],
      max_retries: min(config(:max_retries, 3), 1),
      retry_delay: fn _attempt -> 500 end
    )
  rescue
    # How Finch says that no connection came free in time.
    RuntimeError -> {:error, :busy}
  end

  @doc "The wiki page of the item with this game id, whatever its version is called."
  @spec item_url(integer()) :: String.t()
  def item_url(game_id) do
    config(:base_url, "https://oldschool.runescape.wiki") <>
      "/w/Special:Lookup?type=item&id=#{game_id}"
  end

  defp all_rows(where, offset \\ 0, pages \\ []) do
    with {:ok, rows} <- page(where, offset) do
      if length(rows) < @page_size do
        {:ok, [rows | pages] |> Enum.reverse() |> Enum.concat()}
      else
        all_rows(where, offset + @page_size, [rows | pages])
      end
    end
  end

  defp page(where, offset) do
    fields = Enum.map_join(@fields, ",", &"'#{&1}'")

    # Ordered, because paging through an unordered query can skip rows.
    query =
      "bucket('infobox_item').select(#{fields})#{where}" <>
        ".orderBy('page_name_sub','asc').limit(#{@page_size}).offset(#{offset}).run()"

    with {:ok, body} <- get("/api.php", action: "bucket", format: "json", query: query),
         {:ok, decoded} <- decode(body) do
      case decoded do
        %{"bucket" => rows} when is_list(rows) -> {:ok, rows}
        # A malformed query comes back as a 200 with the complaint in the body.
        %{"error" => message} -> {:error, {:wiki_error, inspect(message)}}
        other -> {:error, {:unexpected_body, other}}
      end
    end
  end

  # `action=raw` serves JSON as text, so decoding cannot be left to Req.
  defp decode(body) when is_binary(body) do
    case Jason.decode(body) do
      {:ok, decoded} -> {:ok, decoded}
      {:error, _reason} -> {:error, {:unexpected_body, String.slice(body, 0, 200)}}
    end
  end

  defp decode(body), do: {:ok, body}

  defp get(path, params, opts \\ []) do
    case Req.get(req(), [url: path, params: params] ++ opts) do
      {:ok, %Req.Response{status: 200, body: body}} -> {:ok, body}
      {:ok, %Req.Response{status: status}} -> {:error, {:unexpected_status, status}}
      {:error, exception} -> {:error, {:transport, exception}}
    end
  end

  defp req do
    [
      base_url: config(:base_url, "https://oldschool.runescape.wiki"),
      headers: [user_agent: config(:user_agent, "osrs-item-importer/1.0")],
      receive_timeout: config(:receive_timeout, :timer.seconds(60)),
      retry: :safe_transient,
      max_retries: config(:max_retries, 3)
    ]
    |> then(fn opts ->
      case config(:plug, nil) do
        nil -> opts
        plug -> Keyword.put(opts, :plug, plug)
      end
    end)
    |> Req.new()
  end

  defp config(key, default) do
    :yabet
    |> Application.get_env(__MODULE__, [])
    |> Keyword.get(key, default)
  end
end
