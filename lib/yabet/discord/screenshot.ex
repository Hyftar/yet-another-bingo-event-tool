defmodule Yabet.Discord.Screenshot do
  @moduledoc """
  Downloads the image attached to a `/submit`.

  Has to happen while the command is being answered: attachment links are signed
  and expire.

  What the file claims to be is not trusted. The bytes decide the content type,
  because the image is later served to admins from our own origin, where an HTML
  file calling itself `drop.png` would run as part of the app.
  """

  @max_bytes 15 * 1024 * 1024
  @hosts ~w(cdn.discordapp.com media.discordapp.net)

  @type image :: %{data: binary(), content_type: String.t()}
  @type error :: :too_large | :not_an_image | {:unavailable, term()}

  @doc "The largest file accepted, in megabytes, for telling a player."
  @spec max_megabytes() :: pos_integer()
  def max_megabytes, do: div(@max_bytes, 1024 * 1024)

  @spec fetch(%{url: String.t(), size: non_neg_integer() | nil}) ::
          {:ok, image()} | {:error, error()}
  def fetch(%{size: size}) when is_integer(size) and size > @max_bytes, do: {:error, :too_large}

  def fetch(%{url: url}) do
    with :ok <- check_host(url),
         {:ok, data} <- download(url) do
      identify(data)
    end
  end

  defp check_host(url) do
    case URI.parse(url) do
      %URI{scheme: "https", host: host} when host in @hosts -> :ok
      %URI{host: host} -> {:error, {:unavailable, {:unexpected_host, host}}}
    end
  end

  defp download(url) do
    case Req.get(req(), url: url) do
      {:ok, %Req.Response{status: 200, body: data}} when byte_size(data) > @max_bytes ->
        {:error, :too_large}

      {:ok, %Req.Response{status: 200, body: data}} ->
        {:ok, data}

      {:ok, %Req.Response{status: status}} ->
        {:error, {:unavailable, {:status, status}}}

      {:error, exception} ->
        {:error, {:unavailable, exception}}
    end
  end

  defp identify(<<0x89, "PNG\r\n", 0x1A, "\n", _rest::binary>> = data),
    do: image(data, "image/png")

  defp identify(<<0xFF, 0xD8, 0xFF, _rest::binary>> = data), do: image(data, "image/jpeg")
  defp identify(<<"GIF8", _rest::binary>> = data), do: image(data, "image/gif")

  defp identify(<<"RIFF", _size::binary-size(4), "WEBP", _rest::binary>> = data),
    do: image(data, "image/webp")

  defp identify(_other), do: {:error, :not_an_image}

  defp image(data, content_type), do: {:ok, %{data: data, content_type: content_type}}

  defp req do
    config = Application.get_env(:yabet, __MODULE__, [])

    [
      decode_body: false,
      redirect: false,
      receive_timeout: :timer.seconds(30),
      retry: :safe_transient,
      max_retries: 2
    ]
    |> Keyword.merge(Keyword.take(config, [:plug, :max_retries]))
    |> Req.new()
  end
end
