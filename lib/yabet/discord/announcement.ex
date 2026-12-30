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

  use Phoenix.VerifiedRoutes,
    endpoint: YabetWeb.Endpoint,
    router: YabetWeb.Router,
    statics: YabetWeb.static_paths()

  alias Yabet.Bingo.Event
  alias Yabet.Bingo.Team
  alias Yabet.Discord.Timestamp
  alias Yabet.Utils.Gp

  # Discord blurple, so the embed reads as coming from the bot rather than as a
  # warning or a success.
  @colour 0x0FA641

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

  @doc "The first message in a channel created for a team: how to play from there."
  @spec team_welcome(Event.t(), Team.t()) :: map()
  def team_welcome(%Event{} = event, %Team{} = team) do
    %{
      content:
        dgettext("discord", "Welcome to the channel of **%{team}** for **%{event}**.",
          team: team.team_name,
          event: event.name
        ),
      allowed_mentions: :none,
      embeds: [
        %{
          title: dgettext("discord", "How to play"),
          color: @colour,
          fields: [
            section(
              dgettext("discord", "Drops"),
              dgettext(
                "discord",
                "Use `/submit` and attach a screenshot of the drop. It counts once an organiser has approved it. You do not have to say which tile it is for, but you can add a note."
              )
            ),
            section(
              dgettext("discord", "Experience, boss kills and other metrics"),
              dgettext(
                "discord",
                "These tiles are tracked automatically through Wise Old Man. There is nothing to submit."
              )
            ),
            section(
              dgettext("discord", "Your board"),
              url(~p"/boards/#{event.id}?#{[team: team.id]}")
            )
          ]
        }
      ]
    }
  end

  defp section(name, value), do: %{name: name, value: value, inline: false}

  defp field(name, value), do: %{name: name, value: value, inline: true}

  defp date(nil), do: unknown()
  defp date(%DateTime{} = at), do: Timestamp.format(at)

  defp prize_pool(nil), do: unknown()
  defp prize_pool(amount) when is_integer(amount), do: "#{Gp.format(amount)} gp"

  defp unknown, do: dgettext("discord", "To be announced")
end
