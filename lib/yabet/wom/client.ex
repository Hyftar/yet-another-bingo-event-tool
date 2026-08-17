defmodule Yabet.WOM.Client do
  @moduledoc """
  Low level HTTP client for the [Wise Old Man API](https://docs.wiseoldman.net/api).

  Endpoint modules (`Yabet.WOM.Players`, `Yabet.WOM.Groups`, ...) are built on
  top of this and are what callers should reach for. This module only handles
  the transport concerns: base URL, headers, query encoding, caching and turning
  responses into `{:ok, body} | {:error, reason}`.

  ## Caching

  WOM allows 20 requests per 60 seconds, or 100 with an API key. Every `GET`
  therefore goes through `Memoize`: identical requests inside the configured
  `:cache_ttl` window are served from ETS instead of hitting the API, and
  concurrent callers asking for the same thing at the same time collapse into a
  single request rather than a thundering herd.

  Failures are never cached, so a blip does not get pinned for the whole TTL.

  Per call overrides:

    * `ttl: 0` (or `cache: false`) skips the cache entirely
    * `ttl: :timer.hours(1)` caches this request for longer than the default
    * `force: true` drops the cached entry and refetches, caching the new value

  `POST` requests are never cached.

  ## Configuration

      config :yabet, Yabet.WOM,
        base_url: "https://api.wiseoldman.net/v2",
        user_agent: "yabet (...)",
        api_key: System.get_env("WOM_API_KEY"),
        cache_ttl: :timer.minutes(5),
        receive_timeout: :timer.seconds(15)
  """

  @type params :: keyword() | map()
  @type opts :: keyword()
  @type error ::
          {:bad_request, String.t()}
          | {:not_found, String.t()}
          | {:rate_limited, String.t()}
          | {:server_error, pos_integer(), String.t()}
          | {:unexpected_status, pos_integer(), term()}
          | {:transport, term()}
  @type result :: {:ok, term()} | {:error, error()}

  @doc """
  Performs a cached `GET` against `path` (relative to the API base URL).

  `params` are given as snake_case atoms and converted to the camelCase the API
  expects, so `[start_date: ~U[2026-08-01 00:00:00Z]]` is sent as
  `startDate=2026-08-01T00:00:00Z`. `nil` values are dropped.
  """
  @spec get(String.t(), params(), opts()) :: result()
  def get(path, params \\ [], opts \\ []) do
    params = encode_params(params)
    key = {__MODULE__, :get, [path, params]}
    ttl = ttl(opts)

    cond do
      ttl <= 0 ->
        request(:get, path, params: params)

      Keyword.get(opts, :force, false) ->
        Memoize.Cache.invalidate(key)
        cache(key, ttl, fn -> request(:get, path, params: params) end)

      true ->
        cache(key, ttl, fn -> request(:get, path, params: params) end)
    end
  end

  @doc """
  Performs an uncached `POST` against `path`, sending `body` as JSON.

  Used for the endpoints that mutate WOM state (forcing a player update,
  asserting a player type, ...), which must never be served from cache.
  """
  @spec post(String.t(), map(), opts()) :: result()
  def post(path, body \\ %{}, _opts \\ []) do
    request(:post, path, json: body)
  end

  @doc """
  Drops every cached WOM response.

  Mostly useful from IEx or tests; day to day the TTL and `force: true` are the
  better tools.
  """
  @spec invalidate_cache() :: integer()
  def invalidate_cache, do: Memoize.invalidate(__MODULE__, :get)

  # Memoize caches whatever the function returns, including error tuples, so an
  # error is evicted right away to keep a transient failure from sticking around
  # for the rest of the TTL.
  defp cache(key, ttl, fun) do
    case Memoize.Cache.get_or_run(key, fun, expires_in: ttl) do
      {:ok, _body} = ok ->
        ok

      {:error, _reason} = error ->
        Memoize.Cache.invalidate(key)
        error
    end
  end

  defp request(method, path, req_opts) do
    opts = Keyword.merge([method: method, url: path], req_opts)

    case Req.request(req(), opts) do
      {:ok, %Req.Response{status: status, body: body}} when status in 200..299 ->
        {:ok, body}

      {:ok, %Req.Response{status: 400, body: body}} ->
        {:error, {:bad_request, message(body)}}

      {:ok, %Req.Response{status: 404, body: body}} ->
        {:error, {:not_found, message(body)}}

      {:ok, %Req.Response{status: 429, body: body}} ->
        {:error, {:rate_limited, message(body)}}

      {:ok, %Req.Response{status: status, body: body}} when status in 500..599 ->
        {:error, {:server_error, status, message(body)}}

      {:ok, %Req.Response{status: status, body: body}} ->
        {:error, {:unexpected_status, status, body}}

      {:error, exception} ->
        {:error, {:transport, exception}}
    end
  end

  defp req do
    opts = [
      base_url: config(:base_url, "https://api.wiseoldman.net/v2"),
      headers: headers(),
      receive_timeout: config(:receive_timeout, :timer.seconds(15)),
      # Req honours the Retry-After header WOM sends on 429s.
      retry: :safe_transient,
      max_retries: config(:max_retries, 3)
    ]

    # Tests configure a `Req.Test` plug here to answer requests in process
    # instead of going over the network.
    case config(:plug, nil) do
      nil -> Req.new(opts)
      plug -> opts |> Keyword.put(:plug, plug) |> Req.new()
    end
  end

  defp headers do
    case config(:api_key, nil) do
      nil -> [user_agent: config(:user_agent, "yabet")]
      key -> [user_agent: config(:user_agent, "yabet"), "x-api-key": key]
    end
  end

  # Errors come back as `{"message": "..."}`.
  defp message(%{"message" => message}) when is_binary(message), do: message
  defp message(body) when is_binary(body), do: body
  defp message(body), do: inspect(body)

  defp ttl(opts) do
    cond do
      Keyword.get(opts, :cache) == false -> 0
      ttl = Keyword.get(opts, :ttl) -> ttl
      true -> config(:cache_ttl, :timer.minutes(5))
    end
  end

  defp config(key, default) do
    :yabet
    |> Application.get_env(Yabet.WOM, [])
    |> Keyword.get(key, default)
  end

  # Params are sorted so that two calls passing the same options in a different
  # order share a cache entry.
  defp encode_params(params) do
    params
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Enum.map(fn {key, value} -> {camelize(key), encode_value(value)} end)
    |> Enum.sort()
  end

  defp camelize(key) do
    [first | rest] = key |> to_string() |> String.split("_")
    Enum.join([first | Enum.map(rest, &String.capitalize/1)])
  end

  defp encode_value(%DateTime{} = value), do: DateTime.to_iso8601(value)
  defp encode_value(%NaiveDateTime{} = value), do: NaiveDateTime.to_iso8601(value)
  defp encode_value(%Date{} = value), do: Date.to_iso8601(value)
  defp encode_value(value) when is_atom(value) and not is_boolean(value), do: to_string(value)
  defp encode_value(value), do: value
end
