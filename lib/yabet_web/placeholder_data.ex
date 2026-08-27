defmodule YabetWeb.PlaceholderData do
  @moduledoc """
  Hard-coded sample rows so the admin pages have something to render.

  Nothing here touches the database. It exists purely so the layout, the empty
  states and the highlighting rules can be looked at before the Ash resources
  are written.

  The dashboard and the event page have moved onto `Yabet.Bingo` and no longer
  read from here. What is left is the review queue, which has nothing real behind
  it yet.

  TODO: delete this module once submissions exist:

    * `pending_submissions/0` -> `Yabet.Bingo.list_submissions!(status: :pending)`
    * `events/0` is only still here to fill the review queue's event filter, whose
      options have to match the placeholder submissions' `event_id`. It goes with
      the rest of that page.

  """

  @doc "Every event an admin can see, newest first."
  def events do
    [
      %{
        id: "1",
        name: "Summer Chaos Bingo",
        status: :running,
        starts_at: ~U[2026-08-18 18:00:00Z],
        ends_at: ~U[2026-08-31 23:59:00Z],
        teams: 6,
        players: 48,
        tiles_completed: 37,
        tiles_total: 100,
        pending_submissions: 12,
        discord_guild: "Rum & Code",
        wom_competition_id: 84_231
      },
      %{
        id: "2",
        name: "Wilderness Week",
        status: :running,
        starts_at: ~U[2026-08-21 12:00:00Z],
        ends_at: ~U[2026-08-28 12:00:00Z],
        teams: 4,
        players: 22,
        tiles_completed: 9,
        tiles_total: 64,
        pending_submissions: 3,
        discord_guild: "Rum & Code",
        wom_competition_id: 84_502
      },
      %{
        id: "3",
        name: "Autumn Raids Bingo",
        status: :open,
        starts_at: ~U[2026-09-05 18:00:00Z],
        ends_at: ~U[2026-09-19 23:59:00Z],
        teams: 2,
        players: 11,
        tiles_completed: 0,
        tiles_total: 81,
        pending_submissions: 0,
        discord_guild: "Rum & Code",
        wom_competition_id: nil
      },
      %{
        id: "4",
        name: "Spring Slayer Sprint",
        status: :finished,
        starts_at: ~U[2026-05-02 18:00:00Z],
        ends_at: ~U[2026-05-16 23:59:00Z],
        teams: 8,
        players: 61,
        tiles_completed: 74,
        tiles_total: 81,
        pending_submissions: 0,
        discord_guild: "Rum & Code",
        wom_competition_id: 79_114
      }
    ]
  end

  @doc "Submissions waiting on an admin decision, oldest first."
  def pending_submissions do
    [
      %{
        id: "s1",
        event_id: "1",
        event_name: "Summer Chaos Bingo",
        team: "Grape Nutz",
        player: "Zezima",
        tile: "Twisted bow",
        points: 25,
        submitted_at: ~U[2026-08-23 14:02:00Z],
        screenshot_url: nil,
        discord_message_url: "https://discord.com/channels/0/0/0",
        status: :pending
      },
      %{
        id: "s2",
        event_id: "1",
        event_name: "Summer Chaos Bingo",
        team: "Bandos Enjoyers",
        player: "B0aty",
        tile: "Any purple from Tombs of Amascut",
        points: 15,
        submitted_at: ~U[2026-08-23 15:47:00Z],
        screenshot_url: nil,
        discord_message_url: "https://discord.com/channels/0/0/0",
        status: :pending
      },
      %{
        id: "s3",
        event_id: "2",
        event_name: "Wilderness Week",
        team: "Pk Or Die",
        player: "Odablock",
        tile: "Voidwaker hilt",
        points: 20,
        submitted_at: ~U[2026-08-23 16:11:00Z],
        screenshot_url: nil,
        discord_message_url: "https://discord.com/channels/0/0/0",
        status: :pending
      }
    ]
  end
end
