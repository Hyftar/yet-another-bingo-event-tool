defmodule Yabet.CronTest do
  use ExUnit.Case, async: true

  alias Yabet.Cron

  doctest Yabet.Cron

  @toronto "America/Toronto"

  defp last(text, now, timezone \\ @toronto) do
    {:ok, cron} = Cron.parse(text)
    Cron.last(cron, now, timezone)
  end

  defp upcoming(text, from, count, timezone \\ @toronto) do
    {:ok, cron} = Cron.parse(text)
    cron |> Cron.upcoming(from, timezone) |> Enum.take(count)
  end

  test "reads what crontabs usually hold, and refuses the rest" do
    for text <- ["0 20 * * *", " 0  9,21 * * MON-FRI ", "5 */6 1 jan *", "@daily", "@Weekly"] do
      assert {:ok, _cron} = Cron.parse(text)
    end

    for text <- ["", "0 20 * *", "0 20 * * * *", "0 25 * * *", "0 0 31 2 *", "@reboot", "@", "é"] do
      assert Cron.parse(text) == {:error, :invalid}
    end

    for text <- ["* * * * *", "0,30 * * * *", "*/5 20 * * *"] do
      assert Cron.parse(text) == {:error, :too_often}
    end
  end

  test "goes by the clock of the timezone, with the current minute included" do
    assert last("0 20 * * *", ~U[2026-08-03 00:00:00Z]) == ~U[2026-08-03 00:00:00Z]
    assert last("0 20 * * *", ~U[2026-08-03 00:00:59Z]) == ~U[2026-08-03 00:00:00Z]
    assert last("0 20 * * *", ~U[2026-08-02 23:59:59Z]) == ~U[2026-08-02 00:00:00Z]
    assert last("0 20 * * *", ~U[2026-08-03 00:00:00Z], "Etc/UTC") == ~U[2026-08-02 20:00:00Z]
    assert last("0 20 * * *", ~U[2026-08-03 00:00:00Z], "Middle/Earth") == nil
  end

  test "lists what comes next, not counting now" do
    assert upcoming("0 9,21 * * *", ~U[2026-08-02 13:00:00Z], 3) ==
             [~U[2026-08-03 01:00:00Z], ~U[2026-08-03 13:00:00Z], ~U[2026-08-04 01:00:00Z]]

    assert upcoming("0 9 * * *", ~U[2026-08-02 13:00:00Z], 1, "Middle/Earth") == []
  end

  test "20:00 stays 20:00 when the clocks change" do
    assert upcoming("0 20 * * *", ~U[2026-10-31 12:00:00Z], 2) ==
             [~U[2026-11-01 00:00:00Z], ~U[2026-11-02 01:00:00Z]]

    assert last("0 20 * * *", ~U[2026-11-02 01:30:00Z]) == ~U[2026-11-02 01:00:00Z]
    assert last("0 20 * * *", ~U[2026-11-02 00:30:00Z]) == ~U[2026-11-01 00:00:00Z]
  end

  # 2:30 on March 8 did not happen: the clock went from 2:00 EST to 3:00 EDT.
  test "makes up for a time that was skipped, once" do
    skipped = ~U[2026-03-08 07:30:00Z]
    assert last("30 2 * * *", ~U[2026-03-08 07:29:00Z]) == nil
    assert last("30 2 * * *", ~U[2026-03-08 07:30:00Z]) == skipped
    assert last("30 2 * * *", ~U[2026-03-08 08:10:00Z]) == skipped

    assert [^skipped, ~U[2026-03-09 06:30:00Z]] =
             upcoming("30 2 * * *", ~U[2026-03-08 00:00:00Z], 2)

    assert upcoming("30 * * * *", ~U[2026-03-08 06:00:00Z], 3) ==
             [~U[2026-03-08 06:30:00Z], skipped, ~U[2026-03-08 08:30:00Z]]
  end

  test "an hourly one keeps going through the repeated hour" do
    [first, second, third] =
      hours = [~U[2026-11-01 05:00:00Z], ~U[2026-11-01 06:00:00Z], ~U[2026-11-01 07:00:00Z]]

    assert upcoming("0 * * * *", ~U[2026-11-01 04:30:00Z], 3) == hours
    assert upcoming("0 * * * *", ~U[2026-11-01 05:30:00Z], 2) == [second, third]
    for at <- hours, do: assert(last("0 * * * *", at) == at)
    assert last("0 * * * *", ~U[2026-11-01 05:59:00Z]) == first
  end

  test "knows which way fixed offsets go, and that an offset is not a zone" do
    assert upcoming("0 20 * * *", ~U[2026-08-02 12:00:00Z], 1, "Etc/GMT+5") ==
             [~U[2026-08-03 01:00:00Z]]

    for timezone <- ["+05:00", "Z", "GMT+5"] do
      assert upcoming("0 20 * * *", ~U[2026-08-02 12:00:00Z], 1, timezone) == []
    end
  end

  # 1:30 on November 1 happened twice.
  test "runs a repeated time the first time around" do
    first = ~U[2026-11-01 05:30:00Z]
    assert last("30 1 * * *", ~U[2026-11-01 05:30:00Z]) == first
    assert last("30 1 * * *", ~U[2026-11-01 06:30:00Z]) == first

    assert [^first, ~U[2026-11-02 06:30:00Z]] =
             upcoming("30 1 * * *", ~U[2026-11-01 00:00:00Z], 2)
  end
end
