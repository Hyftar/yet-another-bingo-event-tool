defmodule Yabet.Bingo.TeamBalancer do
  @moduledoc """
  Splits players into teams that are as alike as possible.

  Knows nothing about bingo. A player is a list of numbers, one per thing to
  balance, centred so that zero is an average player and scaled by how much it
  matters. The best split is the one where every team averages closest to zero on
  every number, squared so that one badly off team is worse than several slightly
  off ones.

  Finding the very best is out of reach beyond a handful of players, so this deals
  them out from the most to the least remarkable and then keeps swapping players
  between teams for as long as that helps. That can get stuck, so it starts over
  from a few other deals and keeps the best. The same input always gives the same
  teams.

  Team sizes never differ by more than one, unless the players who are already
  placed make that impossible.
  """

  @type vector :: [float()]

  # Pairs of players looked at, roughly, before settling. Large events get fewer
  # attempts, and need fewer: there are more swaps to choose from.
  @effort 60_000
  @max_attempts 24
  @max_rounds 40
  @epsilon 1.0e-9

  @doc """
  Assigns each of `players` to one of `teams`.

  `teams` come with the players who are already on them and stay there.
  """
  @spec assign([{player, vector()}], [{team, [vector()]}]) :: %{player => team}
        when player: term(), team: term()
  def assign([], _teams), do: %{}

  def assign(players, [_ | _] = teams) do
    start = Map.new(teams, fn {team, placed} -> {team, {length(placed), total(placed)}} end)
    order = Enum.map(teams, &elem(&1, 0))
    players = Enum.sort_by(players, fn {_player, vector} -> -square(vector) end)

    {_cost, placement} =
      players
      |> deals()
      |> Enum.map(fn deal -> deal |> deal_out(order, start) |> improve(players) end)
      |> Enum.min_by(fn {cost, _placement} -> cost end)

    placement
  end

  defp deals(players) do
    pairs = max(length(players) * length(players), 1)
    attempts = (@effort / pairs) |> ceil() |> min(@max_attempts) |> max(2)
    seed = :rand.seed_s(:exsss, 1)

    {shuffled, _seed} =
      Enum.map_reduce(2..attempts, seed, fn _attempt, seed ->
        {keyed, seed} =
          Enum.map_reduce(players, seed, fn player, seed ->
            {key, seed} = :rand.uniform_s(seed)
            {{key, player}, seed}
          end)

        {keyed |> Enum.sort_by(&elem(&1, 0)) |> Enum.map(&elem(&1, 1)), seed}
      end)

    [players | shuffled]
  end

  defp deal_out(players, order, start) do
    room = room(order, start, length(players))

    {placement, teams, _room} =
      Enum.reduce(players, {%{}, start, room}, fn {player, vector}, {placement, teams, room} ->
        team =
          order
          |> Enum.filter(&(room[&1] > 0))
          |> Enum.min_by(fn team -> dot(elem(teams[team], 1), vector) end)

        {
          Map.put(placement, player, team),
          Map.update!(teams, team, &join(&1, vector)),
          Map.update!(room, team, &(&1 - 1))
        }
      end)

    {placement, teams}
  end

  # How many each team gets, always giving the next place to the smallest.
  defp room(order, start, count) do
    Enum.reduce(1..count, Map.new(order, &{&1, 0}), fn _place, room ->
      smallest = Enum.min_by(order, &(elem(start[&1], 0) + room[&1]))
      Map.update!(room, smallest, &(&1 + 1))
    end)
  end

  defp improve({placement, teams}, players), do: improve(placement, teams, players, @max_rounds)

  defp improve(placement, teams, _players, 0), do: {cost(teams), placement}

  defp improve(placement, teams, players, rounds) do
    case players |> swaps({placement, teams}) |> moves(players) do
      {^placement, _teams} -> {cost(teams), placement}
      {placement, teams} -> improve(placement, teams, players, rounds - 1)
    end
  end

  defp swaps([], state), do: state

  defp swaps([one | rest], state) do
    swaps(rest, Enum.reduce(rest, state, fn other, state -> try_swap(one, other, state) end))
  end

  defp try_swap({one, one_vector}, {other, other_vector}, {placement, teams} = state) do
    one_team = Map.fetch!(placement, one)
    other_team = Map.fetch!(placement, other)

    if one_team == other_team do
      state
    else
      %{^one_team => one_old, ^other_team => other_old} = teams
      one_new = trade(one_old, one_vector, other_vector)
      other_new = trade(other_old, other_vector, one_vector)

      if better?(one_new, other_new, one_old, other_old) do
        {
          %{placement | one => other_team, other => one_team},
          %{teams | one_team => one_new, other_team => other_new}
        }
      else
        state
      end
    end
  end

  # From a team that has one more to one that has one less, which only changes which
  # of the two is the bigger one.
  defp moves(state, players) do
    for(
      {_player, _vector} = player <- players,
      team <- Map.keys(elem(state, 1)),
      do: {player, team}
    )
    |> Enum.reduce(state, fn {{player, vector}, to}, {placement, teams} = state ->
      from = Map.fetch!(placement, player)
      {from_size, _sum} = from_old = Map.fetch!(teams, from)
      {to_size, _sum} = to_old = Map.fetch!(teams, to)

      if from_size == to_size + 1 do
        from_new = leave(from_old, vector)
        to_new = join(to_old, vector)

        if better?(from_new, to_new, from_old, to_old) do
          {%{placement | player => to}, %{teams | from => from_new, to => to_new}}
        else
          state
        end
      else
        state
      end
    end)
  end

  defp better?(one_new, other_new, one_old, other_old) do
    imbalance(one_new) + imbalance(other_new) + @epsilon <
      imbalance(one_old) + imbalance(other_old)
  end

  defp cost(teams), do: teams |> Map.values() |> Enum.map(&imbalance/1) |> Enum.sum()

  defp imbalance({0, _sum}), do: 0.0
  defp imbalance({size, sum}), do: square(sum) / (size * size)

  defp join({size, sum}, vector), do: {size + 1, add(sum, vector)}
  defp leave({size, sum}, vector), do: {size - 1, subtract(sum, vector)}

  defp trade({size, sum}, given, taken), do: {size, sum |> subtract(given) |> add(taken)}

  # An empty sum adds up with a vector of any length.
  defp total(vectors), do: Enum.reduce(vectors, [], &add(&2, &1))

  defp add([], vector), do: vector
  defp add([a | as], [b | bs]), do: [a + b | add(as, bs)]

  defp subtract([], []), do: []
  defp subtract([a | as], [b | bs]), do: [a - b | subtract(as, bs)]

  defp dot([], _vector), do: 0.0
  defp dot([a | as], [b | bs]), do: a * b + dot(as, bs)

  defp square(vector), do: dot(vector, vector)
end
