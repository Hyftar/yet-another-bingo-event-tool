defmodule YabetWeb.BingoComponents.GpAmountTest do
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest, only: [render_component: 2]
  import YabetWeb.BingoComponents.GpAmount, only: [gp_amount: 1]

  defp render(value), do: render_component(&gp_amount/1, value: value)

  test "takes a stored amount or the text of one" do
    for {value, shown} <- [{600_000, "600K gp"}, {"30000000", "30M gp"}, {" 0 ", "0 gp"}] do
      assert render(value) =~ shown
    end
  end

  test "has the exact amount in the tooltip" do
    assert render(1_250_000) =~ ~s(title="1 250 000 gp")
  end

  test "renders nothing for what is not an amount" do
    for value <- [nil, "", "-5", -5, "12abc", "1.5"], do: assert(render(value) == "")
  end
end
