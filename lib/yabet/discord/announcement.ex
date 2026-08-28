defmodule Yabet.Discord.Announcement do
  @moduledoc """
  Builds the messages the bot posts of its own accord, as plain payload maps.

  Pure on purpose: nothing here talks to Discord, so the copy and the layout can
  be asserted on directly. `Yabet.Discord.Announcer` is what sends them.

  Dates are rendered as Discord timestamps rather than formatted here -- see
  `Yabet.Discord.Timestamp` for why that is the only correct choice for a clan
  spread across timezones.
  """

  use Gettext, backend: YabetWeb.Gettext

  alias Yabet.Bingo.Event
  alias Yabet.Discord.Timestamp
  alias Yabet.Utils.Gp

  # Discord blurple, so the embed reads as coming from the bot rather than as a
  # warning or a success.
  @colour 0x0fa641

  @doc """
  The "registration is open" announcement for an event.

  Every date and the prize pool are optional on the model, and an embed field
  cannot be empty, so anything unset says so rather than being left out -- a
  missing "Ends" line reads as an oversight, "To be announced" reads as a plan.
  """
  @spec registration_open(Event.t()) :: map()
  def registration_open(%Event{} = event) do
    %{
      content: dgettext("discord", "Registration is open for **%{event}**", event: event.name),
      embeds: [
        %{
          title: event.name,
          description:
            dgettext(
              "discord",
              """
              Use `/register <osrs username>` to enter. Your account has to exist on Wise Old Man.
              All dates and times are displayed in your local timezone.
              """
            ),
          color: @colour,
          fields: [
            field(dgettext("discord", "Registration closes"), date(event.registration_closes_at)),
            field(dgettext("discord", "Starts"), date(event.starts_at)),
            field(dgettext("discord", "Ends"), date(event.ends_at)),
            field(dgettext("discord", "Prize pool"), prize_pool(event.prize_pool))
          ]
        }
      ]
    }
  end

  defp field(name, value), do: %{name: name, value: value, inline: true}

  defp date(nil), do: unknown()
  defp date(%DateTime{} = at), do: Timestamp.format(at)

  defp prize_pool(nil), do: unknown()
  defp prize_pool(amount) when is_integer(amount), do: "#{Gp.format(amount)} gp"

  defp unknown, do: dgettext("discord", "To be announced")
end
