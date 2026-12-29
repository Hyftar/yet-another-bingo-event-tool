defmodule Yabet.Osrs.BossLogTest do
  use ExUnit.Case, async: true
  doctest Yabet.Osrs.BossLog

  alias Yabet.Osrs.BossLog
  alias Yabet.Osrs.Metric

  test "only names bosses Wise Old Man tracks" do
    assert BossLog.bosses(BossLog.pages()) -- Metric.of_kind(:boss) == []
  end
end
