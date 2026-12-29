defmodule Yabet.Bingo.TeamBalancerTest do
  use ExUnit.Case, async: true

  alias Yabet.Bingo.TeamBalancer

  defp players(count, seed) do
    :rand.seed(:exsss, seed)
    for id <- 1..count, do: {id, [:rand.normal(), :rand.normal(), :rand.normal()]}
  end

  defp sizes(placement), do: placement |> Map.values() |> Enum.frequencies()

  # Written out again rather than borrowed, so that it checks the real one.
  defp cost(placement, players) do
    vectors = Map.new(players)

    placement
    |> Enum.group_by(&elem(&1, 1), &vectors[elem(&1, 0)])
    |> Enum.map(fn {_team, members} ->
      members
      |> Enum.zip_with(&(Enum.sum(&1) / length(members)))
      |> Enum.map(&(&1 * &1))
      |> Enum.sum()
    end)
    |> Enum.sum()
  end

  test "finds the best split there is, when there are few enough to try them all" do
    for seed <- 1..15 do
      players = players(10, seed)

      best =
        for one <- combinations(Enum.map(players, &elem(&1, 0)), 5) do
          players
          |> Map.new(fn {id, _} -> {id, if(id in one, do: :a, else: :b)} end)
          |> cost(players)
        end
        |> Enum.min()

      placement = TeamBalancer.assign(players, a: [], b: [])
      assert_in_delta cost(placement, players), best, 1.0e-6
    end
  end

  test "places everybody, in teams that differ by at most one" do
    for {count, teams} <- [{1, 2}, {3, 5}, {17, 4}, {23, 3}] do
      placement = TeamBalancer.assign(players(count, 1), for(team <- 1..teams, do: {team, []}))
      assert map_size(placement) == count
      sizes = for team <- 1..teams, do: Map.get(sizes(placement), team, 0)
      assert Enum.max(sizes) - Enum.min(sizes) <= 1
    end
  end

  test "makes up for who is already on a team" do
    strong = [2.0]
    players = [{:weak, [-1.0]}, {:average, [0.0]}, {:good, [1.0]}]

    placement = TeamBalancer.assign(players, one: [strong], two: [])
    assert placement == %{weak: :one, average: :two, good: :two}
  end

  test "evens out the sizes first" do
    placement =
      TeamBalancer.assign(players(3, 1), big: List.duplicate([0.0, 0.0, 0.0], 4), small: [])

    assert sizes(placement) == %{small: 3}
  end

  test "gives the same teams for the same players, and has none to give for nobody" do
    players = players(20, 3)
    teams = [a: [], b: [], c: []]
    assert TeamBalancer.assign(players, teams) == TeamBalancer.assign(players, teams)
    assert TeamBalancer.assign([], teams) == %{}
  end

  defp combinations(_list, 0), do: [[]]
  defp combinations([], _size), do: []

  defp combinations([head | tail], size) do
    Enum.map(combinations(tail, size - 1), &[head | &1]) ++ combinations(tail, size)
  end
end
