defmodule Yabet.Discord.Commands.Unregister do
  @moduledoc """
  `/unregister [member]`.

  Withdraws a player from the server's bingo and frees every account they had
  registered, so somebody else -- or they themselves, with a different account --
  can register it.

  A player may only withdraw themselves, and only while registration is open.
  Once the bingo is under way, pulling out is an organiser's decision: the
  accounts are being scored, and quietly releasing them mid-event is the kind of
  thing that gets argued about afterwards.
  """

  use Gettext, backend: YabetWeb.Gettext

  alias Yabet.Bingo.Registration
  alias Yabet.Discord.Commands.Context
  alias Yabet.Discord.Invocation

  import Yabet.Utils.Wrap

  @spec run(Invocation.t(), keyword()) :: {:ok, String.t()} | {:error, String.t()}
  def run(%Invocation{} = invocation, opts \\ []) do
    with {:ok, context} <- Context.build(invocation, opts) do
      unregister(context, opts)
    end
  end

  defp unregister(context, opts) do
    Registration.unregister(
      context.event,
      context.target_id,
      Keyword.put(opts, :force, context.organiser?)
    )
    |> case do
      {:ok, %{usernames: usernames}} -> confirmation(usernames, context) |> wrap(:ok)
      {:error, reason} -> explain(reason, context) |> wrap(:error)
    end
  end

  defp confirmation([], context) do
    dgettext("discord", "%{member} was withdrawn from **%{event}**.",
      member: Context.target_mention(context),
      event: context.event.name
    )
  end

  defp confirmation(usernames, context) do
    dgettext(
      "discord",
      "%{member} was withdrawn from **%{event}**. Released: %{accounts}",
      member: Context.target_mention(context),
      event: context.event.name,
      accounts: Enum.map_join(usernames, ", ", &"`#{&1}`")
    )
  end

  defp explain(:not_registered, context) do
    dgettext("discord", "%{member} is not registered for **%{event}**.",
      member: Context.target_mention(context),
      event: context.event.name
    )
  end

  defp explain(:registration_closed, context) do
    dgettext(
      "discord",
      "Registration for **%{event}** is closed, so you cannot withdraw yourself. Ask an organiser.",
      event: context.event.name
    )
  end

  defp explain({:invalid, _reason}, _context) do
    dgettext("discord", "Something went wrong withdrawing. Ask an organiser.")
  end
end
