defmodule Yabet.Repo.Migrations.BackfillLegacyEvent do
  @moduledoc """
  Moves the pre-Ash `teams` and `players` rows into the new participant model.

  Before this, there was no such thing as an event: `teams` and `players` were
  global, because there had only ever been one bingo running at a time. Every
  existing row therefore belongs to the bingo that is running right now, which
  this migration creates so they have something to point at.

  Raw SQL on purpose. A migration that goes through Ash resources or Ecto schemas
  breaks the moment those modules change shape, and this one has to keep working
  for as long as the repository has history.

  ## What it cannot do

  A participant needs an OSRS account, and an account needs its WOM player id --
  which means an HTTP request per player. Migrations must not make network calls,
  so participants land here with no accounts attached and
  `Yabet.Osrs.Backfill.run/0` links them afterwards.

  It also cannot know which players are the same person. The old `players` table
  recorded a username and a team, nothing that ties two rows to one human, so
  this creates one participant per row. An admin collapses them with
  `Yabet.Bingo.merge_participants/3`.
  """

  use Ecto.Migration

  # Fixed rather than generated, so the id is the same in dev, test and
  # production and `Yabet.Osrs.Backfill` can refer to it.
  @legacy_event_id "a0000000-0000-4000-8000-000000000001"
  @legacy_event_name "End of summer bingo"

  # 2026-08-15 20:30 and 2026-09-27 22:00 America/New_York, in UTC. Both dates
  # fall in EDT (UTC-4), not EST -- August and September are daylight time -- so
  # the offset applied is -04:00.
  @starts_at "2026-08-16 00:30:00"
  @ends_at "2026-09-28 02:00:00"

  def up do
    execute("""
    INSERT INTO events (
      id, name, status, starts_at, ends_at, max_accounts_per_participant,
      inserted_at, updated_at
    )
    VALUES (
      '#{@legacy_event_id}',
      '#{@legacy_event_name}',
      'running',
      '#{@starts_at}',
      '#{@ends_at}',
      1,
      (now() AT TIME ZONE 'utc'),
      (now() AT TIME ZONE 'utc')
    )
    ON CONFLICT (id) DO NOTHING
    """)

    execute("""
    UPDATE teams SET event_id = '#{@legacy_event_id}' WHERE event_id IS NULL
    """)

    # Only now that every row has one can the column match the resource, which
    # declares `allow_nil? false`. Doing it here rather than in the structural
    # migration is the whole reason these are two files.
    execute("ALTER TABLE teams ALTER COLUMN event_id SET NOT NULL")

    # `players.last_updated_at` is a bare `timestamp(0)`, already UTC by
    # convention, so it needs no shifting -- just a widening to microseconds.
    # Players never touched by the updater have none, and fall back to the start
    # of the event.
    execute("""
    INSERT INTO participants (
      id, event_id, team_id, discord_user_id, discord_username, status,
      joined_at, inserted_at, updated_at
    )
    SELECT
      gen_random_uuid(),
      '#{@legacy_event_id}',
      players.team_id,
      NULL,
      NULL,
      'active',
      COALESCE(players.last_updated_at, TIMESTAMP '#{@starts_at}'),
      (now() AT TIME ZONE 'utc'),
      (now() AT TIME ZONE 'utc')
    FROM players
    WHERE NOT EXISTS (
      SELECT 1 FROM participants WHERE participants.event_id = '#{@legacy_event_id}'
    )
    """)
  end

  def down do
    execute("DELETE FROM participants WHERE event_id = '#{@legacy_event_id}'")
    execute("ALTER TABLE teams ALTER COLUMN event_id DROP NOT NULL")
    execute("UPDATE teams SET event_id = NULL WHERE event_id = '#{@legacy_event_id}'")
    execute("DELETE FROM events WHERE id = '#{@legacy_event_id}'")
  end
end
