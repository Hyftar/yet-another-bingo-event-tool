defmodule Yabet.Discord do
  @moduledoc """
  The Discord bot, which is the whole of the player-facing application.

  Players never see the web app: they register with `/register`, they submit
  drops in a channel, and the bot answers them. The web side is for the handful
  of admins who run the event.

  ## How it connects

  A gateway bot, over an outbound websocket, rather than an HTTP interactions
  endpoint. Two reasons: nothing new has to be publicly reachable, so the docker
  stack keeps working unchanged behind whatever it sits behind; and drop
  submissions will need message attachments, which the gateway gives us and an
  interactions endpoint does not.

  ## Why it is started by hand

  `:nostrum` is declared `runtime: false` and listed as an included application,
  so OTP loads it without starting it. That is deliberate: nostrum raises at
  application start when no bot token is configured, which would take `mix test`
  and every tokenless dev shell down with it. `children/0` returns the bot's
  supervision tree only once `DISCORD_BOT_TOKEN` is set (see `config/runtime.exs`),
  and an empty list otherwise.

  Note that this means dev and test run with no Discord connection at all. Code
  that needs to talk to Discord goes through `Yabet.Discord.Api`, which is
  swappable for a stub.
  """

  @doc "Whether a bot token is configured, and so whether the gateway is worth connecting."
  @spec enabled?() :: boolean()
  def enabled? do
    case Application.get_env(:nostrum, :token) do
      token when is_binary(token) and token != "" -> true
      _missing -> false
    end
  end

  @doc """
  The bot's children, for `Yabet.Application`. Empty when no token is configured.

  Order matters: the consumer joins `Nostrum.ConsumerGroup` on boot, and that
  group is started by nostrum's own tree.
  """
  @spec children() :: [Supervisor.child_spec() | module()]
  def children do
    if enabled?(), do: [Nostrum.Application, Yabet.Discord.Consumer], else: []
  end
end
