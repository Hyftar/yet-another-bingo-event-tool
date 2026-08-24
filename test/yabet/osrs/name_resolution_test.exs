defmodule Yabet.Osrs.NameResolutionTest do
  use Yabet.DataCase, async: true

  alias Yabet.Osrs
  alias Yabet.Osrs.AccountName

  import Yabet.Fixtures

  # An account called "Zezima" until 2026-08-10, "Zezima Alt" after.
  setup do
    account = account(%{display_name: "Zezima", username: "zezima"})
    boundary = ~U[2026-08-10 00:00:00.000000Z]

    interval!(account, "Zezima", ~U[2020-01-01 00:00:00.000000Z], boundary, :wom_registration)
    interval!(account, "Zezima Alt", boundary, nil, :wom_name_change)

    %{account: account, boundary: boundary}
  end

  defp interval!(account, display_name, valid_from, valid_to, source) do
    AccountName
    |> Ash.Changeset.for_create(:create, %{
      osrs_account_id: account.id,
      username: Osrs.Username.normalize(display_name),
      display_name: display_name,
      valid_from: valid_from,
      valid_to: valid_to,
      source: source
    })
    |> Ash.create!()
  end

  describe "an exact match" do
    test "the old name resolves inside its interval", %{account: account} do
      assert {:exact, name} = Osrs.resolve_name("Zezima", ~U[2026-01-01 00:00:00.000000Z])
      assert name.osrs_account_id == account.id
      assert name.display_name == "Zezima"
    end

    test "the new name resolves after the rename", %{account: account} do
      assert {:exact, name} = Osrs.resolve_name("Zezima Alt", ~U[2026-08-20 00:00:00.000000Z])
      assert name.osrs_account_id == account.id
    end

    test "underscores and casing do not matter", %{account: account} do
      assert {:exact, name} = Osrs.resolve_name("ZEZIMA_ALT", ~U[2026-08-20 00:00:00.000000Z])
      assert name.osrs_account_id == account.id
    end

    test "the interval is half-open, so the boundary belongs to the new name", %{
      boundary: boundary
    } do
      assert {:exact, %{display_name: "Zezima Alt"}} = Osrs.resolve_name("Zezima Alt", boundary)
      # And the old name does not contain it.
      assert {:soft, _} = Osrs.resolve_name("Zezima", boundary)
    end
  end

  describe "a soft match" do
    test "the old name just after the rename is soft, not a miss", %{boundary: boundary} do
      # WOM records `resolvedAt` when it *notices* a rename, so a submission made
      # shortly after the recorded boundary can legitimately still show the old
      # name. That has to be reviewable, not rejected.
      as_of = DateTime.add(boundary, 6, :hour)

      assert {:soft, [name]} = Osrs.resolve_name("Zezima", as_of)
      assert name.display_name == "Zezima"
    end

    test "the new name just before the rename is also soft", %{boundary: boundary} do
      as_of = DateTime.add(boundary, -6, :hour)

      assert {:soft, [name]} = Osrs.resolve_name("Zezima Alt", as_of)
      assert name.display_name == "Zezima Alt"
    end

    test "the grace window is configurable and bounded", %{boundary: boundary} do
      as_of = DateTime.add(boundary, 6, :hour)

      # Inside the default 48h window.
      assert {:soft, [_]} = Osrs.resolve_name("Zezima", as_of)
      # Outside a one-hour window.
      assert :no_match = Osrs.resolve_name("Zezima", as_of, grace_seconds: 3600)
    end

    test "well outside the window is no match at all", %{boundary: boundary} do
      assert :no_match = Osrs.resolve_name("Zezima", DateTime.add(boundary, 30, :day))
    end
  end

  test "a name nobody has held is no match" do
    assert :no_match = Osrs.resolve_name("Never Existed", ~U[2026-08-20 00:00:00.000000Z])
  end

  test "the database refuses overlapping intervals for one account", %{account: account} do
    assert_raise Ash.Error.Unknown, fn ->
      interval!(
        account,
        "Overlapping",
        ~U[2025-01-01 00:00:00.000000Z],
        ~U[2026-01-01 00:00:00.000000Z],
        :manual
      )
    end
  end

  test "two accounts may hold the same name at different times" do
    # An RSN released and taken over by someone else. WOM archives the old player
    # and mints a new id, and because accounts are keyed on that id the two
    # histories stay separate.
    other = account(%{display_name: "Someone Else"})

    interval!(other, "Zezima", ~U[2026-09-01 00:00:00.000000Z], nil, :wom_name_change)

    assert {:exact, first} = Osrs.resolve_name("Zezima", ~U[2026-01-01 00:00:00.000000Z])
    assert {:exact, second} = Osrs.resolve_name("Zezima", ~U[2026-09-15 00:00:00.000000Z])

    refute first.osrs_account_id == second.osrs_account_id
  end
end
