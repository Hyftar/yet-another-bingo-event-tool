defmodule YabetTest do
  use ExUnit.Case
  doctest Yabet

  test "greets the world" do
    assert Yabet.hello() == :world
  end
end
