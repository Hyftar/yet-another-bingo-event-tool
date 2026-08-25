defmodule Yabet.Discord.Commands.Register do
  @moduledoc """
  `/register <osrs username> [member]`.

  Turns the invocation into a `Yabet.Bingo.Registration.register/3` call and
  turns whatever comes back into something a player can act on. That second part
  is most of this module: "registration failed" is useless, "that name is not on
  the hiscores, log in once and try again" is not.

  The account is echoed back under the display name Wise Old Man holds rather
  than the one that was typed, so a player who typed `zezima` sees `Zezima` and
  can tell at a glance that the right account was found.
  """

  use Gettext, backend: YabetWeb.Gettext

  alias Yabet.Bingo.Registration
  alias Yabet.Discord.Commands.Context
  alias Yabet.Discord.Invocation

  import Yabet.Utils.Wrap

  @username_option "osrs_username"

  @spec run(Invocation.t(), keyword()) :: {:ok, String.t()} | {:error, String.t()}
  def run(%Invocation{} = invocation, opts \\ []) do
    with {:ok, context} <- Context.build(invocation, opts),
         {:ok, username} <- username(invocation) do
      register(context, username, opts)
    end
  end

  defp username(invocation) do
    case Invocation.option(invocation, @username_option) do
      name when is_binary(name) ->
        case String.trim(name) do
          "" -> {:error, dgettext("discord", "Give me an OSRS account name to register.")}
          trimmed -> {:ok, trimmed}
        end

      _missing ->
        dgettext("discord", "Give me an OSRS account name to register.")
        |> wrap(:error)
    end
  end

  defp register(context, username, opts) do
    attrs = %{
      discord_user_id: context.target_id,
      discord_username: context.target_name,
      osrs_username: username
    }

    case Registration.register(
           context.event,
           attrs,
           Keyword.put(opts, :force, context.organiser?)
         ) do
      {:ok, %{account: account}} -> confirmation(account, context) |> wrap(:ok)
      {:error, reason} -> explain(reason, username, context) |> wrap(:error)
    end
  end

  defp confirmation(account, context) do
    dgettext("discord", "`%{account}` was registered for %{member}",
      account: account.display_name,
      member: Context.target_mention(context)
    )
  end

  defp explain(:registration_closed, _username, context) do
    dgettext("discord", "Registration for **%{event}** is closed.", event: context.event.name)
  end

  defp explain(:not_on_hiscores, username, _context) do
    dgettext(
      "discord",
      "Wise Old Man has never heard of `%{account}`. Check the spelling, and make sure the account appears on the hiscores.",
      account: username
    )
  end

  defp explain({:wom_unavailable, _reason}, _username, _context) do
    dgettext("discord", "Wise Old Man did not answer. Give it a minute and try again.")
  end

  defp explain(:account_taken, username, _context) do
    dgettext("discord", "`%{account}` is already playing for somebody else in this bingo.",
      account: username
    )
  end

  defp explain(:already_registered, username, context) do
    dgettext("discord", "`%{account}` is already registered for %{member}.",
      account: username,
      member: Context.target_mention(context)
    )
  end

  defp explain({:account_cap, cap}, _username, context) do
    dngettext(
      "discord",
      "%{member} has already registered an account, and this bingo allows one per player. Unregister first to swap it.",
      "%{member} has already registered %{count} accounts, which is all this bingo allows.",
      cap,
      member: Context.target_mention(context)
    )
  end

  defp explain({:invalid, _reason}, username, _context) do
    dgettext("discord", "Something went wrong registering `%{account}`. Ask an organiser.",
      account: username
    )
  end
end
