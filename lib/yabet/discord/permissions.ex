defmodule Yabet.Discord.Permissions do
  @moduledoc """
  Decides whether the player who ran a command may act on somebody else's behalf.

  `/register` and `/unregister` both take an optional member, and that argument
  is the difference between "sign me up" and "sign that person up" -- or worse,
  "drop that person out". Anyone able to manage the server is treated as an
  organiser; `:administrator` and guild ownership already imply it, because
  `Nostrum.Struct.Guild.Member.guild_permissions/2` resolves those before we see
  the list.

  Failing closed matters here: if the guild is not cached, or the command came
  from a DM, the answer is no. The cost of a false negative is an organiser being
  told to try again; the cost of a false positive is one player unregistering
  another.
  """

  alias Yabet.Discord.Api
  alias Yabet.Discord.Invocation

  @organiser_permission :manage_guild

  @spec organiser?(Invocation.t()) :: boolean()
  def organiser?(%Invocation{source: source}) do
    case Api.member_permissions(source) do
      {:ok, permissions} -> @organiser_permission in permissions
      {:error, _reason} -> false
    end
  end
end
