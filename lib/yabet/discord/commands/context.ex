defmodule Yabet.Discord.Commands.Context do
  @moduledoc """
  Resolves the two things every command needs before it can do anything: which
  event, and on whose behalf.

  `/register`, `/unregister` and `/submit` fail in exactly the same ways here -- no
  bingo in this server, two bingos in this server, a player pointing the
  optional member argument at somebody else without being allowed to -- so the
  refusals and their copy live in one place instead of being duplicated and
  drifting apart.

  `organiser?` is resolved once and carried, because it decides two separate
  things: whether the member argument is allowed at all, and whether the
  registration window applies. An organiser can register or withdraw somebody
  after registration has closed; that is most of the reason the argument exists.
  """

  use Gettext, backend: YabetWeb.Gettext

  alias Yabet.Discord.EventLookup
  alias Yabet.Discord.Invocation
  alias Yabet.Discord.Mention
  alias Yabet.Discord.Permissions

  import Yabet.Utils.Wrap

  @member_option "member"

  @enforce_keys [:event, :target_id, :organiser?, :on_behalf?]
  defstruct [:event, :target_id, :target_name, :organiser?, :on_behalf?]

  @type t :: %__MODULE__{
          event: Yabet.Bingo.Event.t(),
          target_id: String.t(),
          target_name: String.t() | nil,
          organiser?: boolean(),
          on_behalf?: boolean()
        }

  @doc """
  Resolves the context, or the refusal to answer with.

  `:lookup` picks the event and defaults to `EventLookup.for_guild/2`; every other
  option goes to Ash.
  """
  @spec build(Invocation.t(), keyword()) :: {:ok, t()} | {:error, String.t()}
  def build(%Invocation{} = invocation, opts \\ []) do
    {lookup, opts} = Keyword.pop(opts, :lookup, &EventLookup.for_guild/2)

    with {:ok, event} <- fetch_event(invocation, lookup, opts) do
      organiser? = Permissions.organiser?(invocation)

      case target(invocation, organiser?) do
        {:ok, target} ->
          %__MODULE__{
            event: event,
            target_id: target.id,
            target_name: target.name,
            organiser?: organiser?,
            on_behalf?: target.on_behalf?
          }
          |> wrap(:ok)

        {:error, message} ->
          {:error, message}
      end
    end
  end

  @doc "How the target should be referred to in an answer: a mention, so it pings them."
  @spec target_mention(t()) :: String.t()
  def target_mention(%__MODULE__{target_id: id}), do: Mention.user(id)

  defp fetch_event(invocation, lookup, opts) do
    case lookup.(invocation.guild_id, opts) do
      {:ok, event} ->
        {:ok, event}

      {:error, :no_event} ->
        dgettext("discord", "No bingo is taking part in this server right now.")
        |> wrap(:error)

      {:error, :ambiguous} ->
        dgettext(
          "discord",
          "More than one bingo is running in this server, so I cannot tell which one you mean. An organiser will have to sort this out."
        )
        |> wrap(:error)

      {:error, :not_in_guild} ->
        dgettext("discord", "Run this in the server hosting the bingo.")
        |> wrap(:error)
    end
  end

  defp target(invocation, organiser?) do
    case Invocation.user_option(invocation, @member_option) do
      nil ->
        %{id: invocation.caller_id, name: invocation.caller_name, on_behalf?: false}
        |> wrap(:ok)

      {id, name} ->
        on_behalf(invocation, organiser?, id, name)
    end
  end

  defp on_behalf(invocation, organiser?, id, name) do
    cond do
      # Naming yourself is harmless and is what a player does when they are not
      # sure the argument is optional, so it does not need the permission.
      id == invocation.caller_id ->
        %{id: id, name: invocation.caller_name, on_behalf?: false}
        |> wrap(:ok)

      organiser? ->
        %{id: id, name: name, on_behalf?: true}
        |> wrap(:ok)

      true ->
        dgettext("discord", "Only organisers can do this on somebody else's behalf.")
        |> wrap(:error)
    end
  end
end
