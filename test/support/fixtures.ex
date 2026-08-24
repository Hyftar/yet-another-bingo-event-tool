defmodule Yabet.Fixtures do
  @moduledoc """
  Fixtures for the participant model.

  Everything an event needs to exist is created with `Ash.create!`, so the same
  validations that guard production apply here. WOM payloads are plain maps
  shaped like the real API responses, taken from live calls against
  `api.wiseoldman.net`.
  """

  alias Yabet.Bingo
  alias Yabet.Osrs

  @doc "An event, running, one account per participant unless told otherwise."
  def event(attrs \\ %{}) do
    attrs =
      Map.merge(
        %{
          name: "Test Bingo",
          status: :running,
          starts_at: ~U[2026-08-01 00:00:00.000000Z],
          ends_at: ~U[2026-08-31 00:00:00.000000Z],
          max_accounts_per_participant: 1
        },
        attrs
      )

    Bingo.create_event!(attrs)
  end

  def team(event, attrs \\ %{}) do
    Bingo.create_team!(Map.merge(%{team_name: "Grape Nutz", event_id: event.id}, attrs))
  end

  def participant(event, attrs \\ %{}) do
    Bingo.create_participant!(
      Map.merge(
        %{event_id: event.id, discord_user_id: "#{System.unique_integer([:positive])}"},
        attrs
      )
    )
  end

  @doc "An OSRS account, written directly rather than through WOM."
  def account(attrs \\ %{}) do
    unique = System.unique_integer([:positive])

    attrs =
      Map.merge(
        %{
          wom_player_id: unique,
          username: "player #{unique}",
          display_name: "Player #{unique}",
          account_type: :regular,
          build: :main,
          wom_status: :active,
          wom_registered_at: ~U[2020-01-01 00:00:00.000000Z]
        },
        attrs
      )

    Osrs.Account
    |> Ash.Changeset.for_create(:upsert_from_wom, attrs)
    |> Ash.create!()
  end

  @doc """
  A WOM `PlayerDetails` payload, shaped like the real one.

  Trimmed to the fields the sync reads, plus a `latestSnapshot` with one skill
  and one boss so the extracted columns have something to pull from.
  """
  def wom_player_details(attrs \\ %{}) do
    Map.merge(
      %{
        "id" => 1135,
        "username" => "zezima",
        "displayName" => "Zezima",
        "type" => "regular",
        "build" => "main",
        "status" => "active",
        "country" => nil,
        "combatLevel" => 70,
        "registeredAt" => "2020-04-22T18:54:52.487Z",
        "updatedAt" => "2026-08-24T02:19:55.757Z",
        "lastChangedAt" => "2026-02-25T13:00:53.033Z",
        "latestSnapshot" => wom_snapshot()
      },
      attrs
    )
  end

  def wom_snapshot(attrs \\ %{}) do
    Map.merge(
      %{
        "id" => 555_001,
        "playerId" => 1135,
        "createdAt" => "2026-08-23T12:00:00.000Z",
        "importedAt" => nil,
        "data" => %{
          "skills" => %{
            "overall" => %{
              "metric" => "overall",
              "experience" => 27_957_906,
              "rank" => 1_619_928,
              "level" => 1466,
              "ehp" => 111.43204
            }
          },
          # -1 is WOM's "unranked". The extracted columns must not carry it
          # through as a real value.
          "bosses" => %{
            "zulrah" => %{"metric" => "zulrah", "kills" => -1, "rank" => -1, "ehb" => 0}
          },
          "activities" => %{},
          "computed" => %{
            "ehp" => %{"metric" => "ehp", "value" => 111.43204, "rank" => 1_024_682},
            "ehb" => %{"metric" => "ehb", "value" => 0, "rank" => 500_000}
          }
        }
      },
      attrs
    )
  end

  @doc """
  A WOM name-change record.

  `resolvedAt` is the field that matters: it is when WOM resolved the rename, and
  becomes the interval boundary.
  """
  def wom_name_change(attrs \\ %{}) do
    Map.merge(
      %{
        "id" => System.unique_integer([:positive]),
        "playerId" => 1135,
        "oldName" => "Zezima",
        "newName" => "Zezima Alt",
        "status" => "approved",
        "reviewContext" => nil,
        "resolvedAt" => "2026-08-10T00:00:00.000Z",
        "createdAt" => "2026-08-09T00:00:00.000Z",
        "updatedAt" => "2026-08-10T00:00:00.000Z"
      },
      attrs
    )
  end
end
