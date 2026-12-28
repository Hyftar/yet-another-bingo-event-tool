defmodule Yabet.Utils.GpTest do
  use ExUnit.Case, async: true

  alias Yabet.Utils.Gp

  doctest Yabet.Utils.Gp

  test "picks the largest unit the amount reaches" do
    assert Gp.format(999) == "999"
    assert Gp.format(1_000) == "1K"
    assert Gp.format(999_999) == "1000K"
    assert Gp.format(1_000_000) == "1M"
    assert Gp.format(2_147_483_647) == "2.1B"
    assert Gp.format(5_000_000_000_000) == "5T"
  end

  test "keeps one decimal, and drops it when it is zero" do
    assert Gp.format(1_500_000) == "1.5M"
    assert Gp.format(1_050_000) == "1.1M"
    assert Gp.format(50_000_000) == "50M"
  end

  test "survives amounts no float can hold" do
    assert Gp.format(Integer.pow(10, 400)) =~ "T"
  end

  test "handles zero and negatives" do
    assert Gp.format(0) == "0"
    assert Gp.format(-50_000_000) == "-50M"
  end
end
