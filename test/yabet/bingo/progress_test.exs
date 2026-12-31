defmodule Yabet.Bingo.ProgressTest do
  use ExUnit.Case, async: true

  alias Yabet.Bingo.Progress
  alias Yabet.Bingo.Requirement

  defp group(id, operator, children, count \\ 1) do
    node(%{id: id, kind: :group, operator: operator, required_count: count}, children)
  end

  defp item(id, quantity \\ 1), do: node(%{id: id, kind: :item, quantity: quantity}, [])

  defp metric(id, metric, target),
    do: node(%{id: id, kind: :metric, metric: metric, target: target}, [])

  defp node(attrs, children), do: %{requirement: struct!(Requirement, attrs), children: children}

  defp done?(tree, approved, gains \\ %{}) do
    Progress.evaluate(tree, %{approved: approved, gains: gains})[tree.requirement.id].done?
  end

  test "an AND group needs every child" do
    tree = group("g", :and, [item("a"), item("b")])

    refute done?(tree, %{"a" => 1})
    assert done?(tree, %{"a" => 1, "b" => 1})
  end

  test "an OR group needs any child" do
    tree = group("g", :or, [item("a"), item("b")])

    refute done?(tree, %{})
    assert done?(tree, %{"b" => 1})
  end

  test "a COUNT group needs that many children" do
    tree = group("g", :count, [item("a"), item("b"), item("c")], 2)

    refute done?(tree, %{"a" => 5})
    assert done?(tree, %{"a" => 1, "c" => 1})
  end

  test "a COUNT group asking for more than it holds is never done" do
    refute done?(group("g", :count, [item("a")], 2), %{"a" => 9})
  end

  test "a TOTAL group counts the same goal again each time it is reached" do
    tree = group("g", :total, [item("a"), item("b")], 3)

    refute done?(tree, %{"a" => 2})
    assert done?(tree, %{"a" => 3})
    assert done?(tree, %{"a" => 2, "b" => 1})
  end

  test "a TOTAL group only counts a goal reached in full" do
    tree = group("g", :total, [item("a", 2), metric("m", "zulrah", 500)], 3)
    statuses = Progress.evaluate(tree, %{approved: %{"a" => 3}, gains: %{"zulrah" => 999}})

    assert statuses["g"] == %{done?: false, current: 2, target: 3}
    assert done?(tree, %{"a" => 3}, %{"zulrah" => 1000})
  end

  test "a TOTAL group counts a group in it once" do
    tree = group("g", :total, [item("a"), group("inner", :or, [item("b")])], 2)

    refute done?(tree, %{"b" => 5})
    assert done?(tree, %{"a" => 1, "b" => 5})
  end

  test "an empty group is never done, whatever its operator" do
    for operator <- [:and, :or, :count, :total] do
      refute done?(group("g", operator, []), %{})
    end

    refute done?(group("g", :and, [item("a"), group("empty", :and, [])]), %{"a" => 1})
  end

  test "groups nest" do
    tree = group("g", :and, [item("a"), group("inner", :or, [item("b"), item("c")])])

    refute done?(tree, %{"b" => 1, "c" => 1})
    assert done?(tree, %{"a" => 1, "c" => 1})
  end

  test "goals report how far along they are" do
    tree = group("g", :and, [item("a", 3), metric("m", "zulrah", 500)])
    statuses = Progress.evaluate(tree, %{approved: %{"a" => 2}, gains: %{"zulrah" => 500}})

    assert statuses["a"] == %{done?: false, current: 2, target: 3}
    assert statuses["m"] == %{done?: true, current: 500, target: 500}
    assert statuses["g"] == %{done?: false, current: 1, target: 2}
  end
end
