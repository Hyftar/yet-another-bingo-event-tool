defmodule Yabet.WOM.Client do
  @moduledoc """
  Low level HTTP client for the [Wise Old Man API](https://docs.wiseoldman.net/api).

  Endpoint modules (`Yabet.WOM.Players`, `Yabet.WOM.Groups`, ...) are built on
  top of this and are what callers should reach for. This module only handles
  the transport concerns: base URL, headers, query encoding and turning
  responses into `{:ok, body} | {:error, reason}`.

  Nothing is cached: every call hits the API, so a read always reflects WOM's
  current state. WOM allows 20 requests per 60 seconds, or 100 with an API key,
  so prefer the bulk endpoints over looping per player.

  ## Configuration

      config :yabet, Yabet.WOM,
        base_url: "https://api.wiseoldman.net/v2",
        user_agent: "yabet (...)",
        api_key: System.get_env("WOM_API_KEY"),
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
  Performs a `GET` against `path` (relative to the API base URL).

  `params` are given as snake_case atoms and converted to the camelCase the API
  expects, so `[start_date: ~U[2026-08-01 00:00:00Z]]` is sent as
  `startDate=2026-08-01T00:00:00Z`. `nil` values are dropped, and a list is sent as one
  parameter per value: `metrics=zulrah&metrics=mining`.

  `opts` is accepted for the endpoint modules to pass their leftover options
  through and is currently unused.
  """
  @spec get(String.t(), params(), opts()) :: result()
  def get(path, params \\ [], _opts \\ []) do
    request(:get, path <> query(params), [])
  end

  @doc """
  Performs a `POST` against `path`, sending `body` as JSON.

  Used for the endpoints that mutate WOM state (forcing a player update,
  asserting a player type, ...).
  """
  @spec post(String.t(), map(), opts()) :: result()
  def post(path, body \\ %{}, _opts \\ []) do
    request(:post, path, json: body)
  end

  @doc """
  Performs a `PUT` against `path`, sending `body` as JSON.
  """
  @spec put(String.t(), map(), opts()) :: result()
  def put(path, body, _opts \\ []) do
    request(:put, path, json: body)
  end

  @doc """
  Performs a `DELETE` against `path`. WOM reads the verification code from its body.
  """
  @spec delete(String.t(), map(), opts()) :: result()
  def delete(path, body, _opts \\ []) do
    request(:delete, path, json: body)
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

      # Without the value: it may be the API key, and these errors get logged.
      {:error, %Req.HTTPError{reason: {:invalid_header_value, name, _value}}} ->
        {:error, {:transport, {:invalid_header_value, name}}}

      {:error, exception} ->
        {:error, {:transport, exception}}
    end
  end

  defp req do
    opts = [
      base_url: config(:base_url, "https://api.wiseoldman.net/v2"),
      headers: headers(),
      receive_timeout: config(:receive_timeout, :timer.seconds(15)),
      # Req honours the Retry-After header WOM sends on 429s. Only reads are repeated:
      # a creation that timed out may still have gone through.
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

  defp config(key, default) do
    :yabet
    |> Application.get_env(Yabet.WOM, [])
    |> Keyword.get(key, default)
  end

  # Not through the `:params` of Req, which keeps only the last of a repeated key.
  defp query(params) do
    case encode_params(params) do
      [] -> ""
      params -> "?" <> URI.encode_query(params)
    end
  end

  defp encode_params(params) do
    params
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Enum.flat_map(fn {key, value} ->
      for value <- List.wrap(value), do: {camelize(key), encode_value(value)}
    end)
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
