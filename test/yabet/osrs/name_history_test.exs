defmodule Yabet.Osrs.NameHistoryTest do
  use ExUnit.Case, async: true

  alias Yabet.Osrs.NameHistory

  import Yabet.Fixtures, only: [wom_name_change: 1]

  @account %{
    display_name: "Zezima Alt",
    wom_registered_at: ~U[2020-04-22 18:54:52.487000Z],
    wom_last_changed_at: ~U[2026-08-10 00:00:00.000000Z]
  }

  describe "with no changes on record" do
    test "the current name covers everything since WOM first saw the account" do
      account = %{@account | display_name: "Zezima"}

      assert [interval] = NameHistory.build(account, [])

      assert interval.display_name == "Zezima"
      assert interval.username == "zezima"
      assert interval.valid_from == account.wom_registered_at
      assert interval.valid_to == nil
      assert interval.source == :wom_current
    end

    test "falls back to the OSRS launch date when WOM has no registration date" do
      account = %{@account | display_name: "Zezima", wom_registered_at: nil}

      assert [%{valid_from: ~U[2013-02-22 00:00:00.000000Z]}] = NameHistory.build(account, [])
    end
  end

  describe "with one change" do
    test "splits into the old name and the new one" do
      change = wom_name_change(%{"resolvedAt" => "2026-08-10T00:00:00.000Z"})

      assert [old, new] = NameHistory.build(@account, [change])

      assert old.display_name == "Zezima"
      assert old.valid_from == @account.wom_registered_at
      assert old.valid_to == ~U[2026-08-10 00:00:00.000Z]
      assert old.source == :wom_registration
      # The initial interval is closed by a change, not opened by one, so it
      # carries no change id.
      assert old.wom_name_change_id == nil

      assert new.display_name == "Zezima Alt"
      assert new.valid_from == ~U[2026-08-10 00:00:00.000Z]
      assert new.valid_to == nil
      assert new.source == :wom_name_change
      assert new.wom_name_change_id == change["id"]
    end

    test "intervals meet exactly, with no gap or overlap" do
      change = wom_name_change(%{})

      assert [old, new] = NameHistory.build(@account, [change])
      assert old.valid_to == new.valid_from
    end
  end

  describe "with several changes" do
    test "orders them oldest first regardless of the order WOM returned" do
      changes = [
        wom_name_change(%{
          "id" => 3,
          "oldName" => "Zezima Two",
          "newName" => "Zezima Alt",
          "resolvedAt" => "2026-08-10T00:00:00.000Z"
        }),
        wom_name_change(%{
          "id" => 1,
          "oldName" => "Zezima",
          "newName" => "Zezima One",
          "resolvedAt" => "2022-01-01T00:00:00.000Z"
        }),
        wom_name_change(%{
          "id" => 2,
          "oldName" => "Zezima One",
          "newName" => "Zezima Two",
          "resolvedAt" => "2024-06-01T00:00:00.000Z"
        })
      ]

      intervals = NameHistory.build(@account, changes)

      assert Enum.map(intervals, & &1.display_name) ==
               ["Zezima", "Zezima One", "Zezima Two", "Zezima Alt"]

      # Every boundary lines up, which is what the exclusion constraint requires.
      intervals
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.each(fn [earlier, later] ->
        assert earlier.valid_to == later.valid_from
      end)

      assert List.last(intervals).valid_to == nil
      assert Enum.count(intervals, &is_nil(&1.valid_to)) == 1
    end
  end

  describe "changes it refuses to trust" do
    test "ignores pending and denied changes" do
      changes = [
        wom_name_change(%{"status" => "pending", "resolvedAt" => nil}),
        wom_name_change(%{"status" => "denied", "newName" => "Never Happened"})
      ]

      account = %{@account | display_name: "Zezima"}

      assert [only] = NameHistory.build(account, changes)
      assert only.display_name == "Zezima"
      assert only.source == :wom_current
    end

    test "ignores an approved change with no resolvedAt, since it cannot be placed" do
      account = %{@account | display_name: "Zezima"}

      assert [only] = NameHistory.build(account, [wom_name_change(%{"resolvedAt" => nil})])
      assert only.source == :wom_current
    end
  end

  describe "capitalization-only renames" do
    test "are kept as real intervals but normalize to the same username" do
      change =
        wom_name_change(%{
          "oldName" => "Lynx Titan",
          "newName" => "Lynx titan",
          "resolvedAt" => "2023-10-27T17:19:22.495Z"
        })

      account = %{@account | display_name: "Lynx titan"}

      assert [old, new] = NameHistory.build(account, [change])

      assert old.display_name == "Lynx Titan"
      assert new.display_name == "Lynx titan"
      # Which is why matching never has to care which interval it landed in.
      assert old.username == new.username
    end
  end

  describe "when WOM's change list is behind the account" do
    test "closes the stale interval and adds the name we can see is current" do
      # WOM says the last rename produced "Zezima Alt", but the account now reads
      # "Zezima Final" -- a rename WOM has noticed on the player but not yet
      # published as a change record.
      change = wom_name_change(%{"resolvedAt" => "2026-08-10T00:00:00.000Z"})

      account = %{
        @account
        | display_name: "Zezima Final",
          wom_last_changed_at: ~U[2026-08-20 00:00:00.000000Z]
      }

      assert [_old, superseded, current] = NameHistory.build(account, [change])

      assert superseded.display_name == "Zezima Alt"
      assert superseded.valid_to == ~U[2026-08-20 00:00:00.000000Z]

      assert current.display_name == "Zezima Final"
      assert current.valid_from == ~U[2026-08-20 00:00:00.000000Z]
      assert current.valid_to == nil
      assert current.source == :wom_current
    end

    test "never produces an empty interval, even when lastChangedAt predates the rename" do
      # `wom_last_changed_at` older than the interval it would close would give a
      # zero-length or negative range, which the exclusion constraint would treat
      # as empty and silently accept -- losing the name.
      change = wom_name_change(%{"resolvedAt" => "2026-08-10T00:00:00.000Z"})

      account = %{
        @account
        | display_name: "Zezima Final",
          wom_last_changed_at: ~U[2020-01-01 00:00:00.000000Z]
      }

      assert [_old, superseded, current] = NameHistory.build(account, [change])

      assert DateTime.compare(superseded.valid_to, superseded.valid_from) == :gt
      assert current.valid_from == superseded.valid_to
    end
  end
end
