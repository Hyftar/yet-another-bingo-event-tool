defmodule Yabet.WOM.LabelTest do
  use ExUnit.Case, async: true

  alias Yabet.WOM.Label

  test "runs whitespace together, and cuts without leaving a space at the end" do
    assert Label.fit("  Grape \t Nutz\n", 30) == "Grape Nutz"
    assert Label.fit("Grape Nutz", 6) == "Grape"
  end

  test "counts like JavaScript, and never cuts a character in two" do
    # One surrogate pair each, and a flag is two of those.
    assert Label.fit("🍇🍇🍇", 5) == "🍇🍇"
    assert Label.fit("🇨🇦🇨🇦", 7) == "🇨🇦"
    assert Label.fit("éé", 2) == "éé"
  end
end
