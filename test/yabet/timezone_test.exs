defmodule Yabet.TimezoneTest do
  use ExUnit.Case, async: true

  alias Yabet.Timezone

  doctest Yabet.Timezone

  describe "known?/1" do
    test "accepts IANA names and refuses anything else" do
      assert Timezone.known?("Etc/UTC")
      assert Timezone.known?("Europe/Paris")
      refute Timezone.known?("EDT")
      refute Timezone.known?("")
      refute Timezone.known?(:"America/Toronto")
    end
  end

  describe "to_zone/2" do
    test "keeps the instant and moves the clock" do
      utc = ~U[2026-08-18 18:00:00Z]

      assert {:ok, sydney} = Timezone.to_zone(utc, "Australia/Sydney")
      assert sydney.time_zone == "Australia/Sydney"
      # A day later where it is already tomorrow.
      assert sydney.day == 19
      assert sydney.hour == 4
      assert DateTime.compare(sydney, utc) == :eq
    end

    test "follows daylight saving for the date it is given" do
      assert {:ok, summer} = Timezone.to_zone(~U[2026-08-18 18:00:00Z], "America/Toronto")
      assert {:ok, winter} = Timezone.to_zone(~U[2026-12-18 18:00:00Z], "America/Toronto")

      assert {summer.hour, summer.zone_abbr} == {14, "EDT"}
      assert {winter.hour, winter.zone_abbr} == {13, "EST"}
    end
  end

  describe "to_utc/2" do
    test "round trips a wall clock through its zone" do
      assert {:ok, utc} = Timezone.to_utc(~N[2026-08-18 14:00:00], "America/Toronto")
      assert utc == ~U[2026-08-18 18:00:00Z]

      assert {:ok, at} = Timezone.to_zone(utc, "America/Toronto")
      assert NaiveDateTime.truncate(DateTime.to_naive(at), :second) == ~N[2026-08-18 14:00:00]
    end

    test "takes the first reading of an hour daylight saving repeated" do
      # 01:30 happens twice on 2026-11-01 in Toronto: once on EDT, once on EST.
      assert {:ok, utc} = Timezone.to_utc(~N[2026-11-01 01:30:00], "America/Toronto")

      assert utc == ~U[2026-11-01 05:30:00Z]
      assert {:ok, %{zone_abbr: "EDT"}} = Timezone.to_zone(utc, "America/Toronto")
    end

    test "refuses an hour daylight saving skipped" do
      # Clocks jump 02:00 -> 03:00 on 2026-03-08 in Toronto, so 02:30 never was.
      assert Timezone.to_utc(~N[2026-03-08 02:30:00], "America/Toronto") ==
               {:error, :nonexistent_wall_clock}
    end

    test "refuses a zone it does not know" do
      assert Timezone.to_utc(~N[2026-08-18 14:00:00], "Middle/Earth") ==
               {:error, :unknown_time_zone}
    end
  end
end
