defmodule Yabet.Utils.DateTimeTest do
  use ExUnit.Case, async: true

  import Yabet.Utils.DateTime

  @at ~U[2026-08-18 18:00:00Z]
  @to ~U[2026-08-31 23:59:00Z]

  setup do
    locale = Gettext.get_locale(YabetWeb.Gettext)
    on_exit(fn -> Gettext.put_locale(YabetWeb.Gettext, locale) end)
  end

  describe "format_datetime/2" do
    test "formats in UTC when no zone is given" do
      Gettext.put_locale(YabetWeb.Gettext, "en")
      assert format_datetime(@at) == "Aug 18, 18:00 UTC"
    end

    test "renders the time in the zone it is given, and names it" do
      Gettext.put_locale(YabetWeb.Gettext, "en")

      assert format_datetime(@at, "America/Toronto") == "Aug 18, 14:00 EDT"
      assert format_datetime(@at, "Australia/Sydney") == "Aug 19, 04:00 AEST"
    end

    test "follows the locale into the month name and the order of the parts" do
      Gettext.put_locale(YabetWeb.Gettext, "fr")

      assert format_datetime(@at) == "18 août, 18:00 UTC"
      assert format_datetime(@at, "America/Toronto") == "18 août, 14:00 EDT"
    end

    test "falls back to UTC for a zone that does not exist" do
      Gettext.put_locale(YabetWeb.Gettext, "en")
      assert format_datetime(@at, "Middle/Earth") == "Aug 18, 18:00 UTC"
    end

    test "renders a placeholder for a missing datetime" do
      assert format_datetime(nil) == "--"
      assert format_datetime(nil, "America/Toronto") == "--"
    end
  end

  describe "format_range/3" do
    test "joins a start and an end, with the year on the end only" do
      Gettext.put_locale(YabetWeb.Gettext, "en")
      assert format_range(@at, @to) == "Aug 18 to Aug 31, 2026, UTC"
    end

    test "localises both ends" do
      Gettext.put_locale(YabetWeb.Gettext, "fr")
      assert format_range(@at, @to) == "18 août to 31 août 2026, UTC"
    end

    test "takes the zone into account when it changes the date" do
      Gettext.put_locale(YabetWeb.Gettext, "en")

      # 23:59 UTC is already the next day in Sydney.
      assert format_range(@at, @to, "Australia/Sydney") == "Aug 19 to Sep 1, 2026, AEST"
    end

    test "says so when there are no dates" do
      assert format_range(nil, nil) == "Dates not set"
      assert format_range(nil, nil, "America/Toronto") == "Dates not set"
    end
  end
end
