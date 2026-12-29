defmodule Yabet.Bingo.PlayerStats do
  @moduledoc """
  What a participant brings to a team, over all the accounts they registered.

  Levels are those of their best account, since an alt does not make them any
  better. Experience and kills add up. An account Wise Old Man has no snapshot of
  says nothing, and a participant with only those has `nil` everywhere, which is
  not the same as zero.
  """

  alias Yabet.Osrs.Metric

  defstruct [:total_level, :overall_experience, :combat_level, :kills, :captured_at]

  @type t :: %__MODULE__{
          total_level: non_neg_integer() | nil,
          overall_experience: non_neg_integer() | nil,
          combat_level: pos_integer() | nil,
          kills: %{String.t() => non_neg_integer()} | nil,
          captured_at: DateTime.t() | nil
        }

  @doc "Combines accounts that have their `:current_snapshot` loaded."
  @spec from_accounts([Yabet.Osrs.Account.t()]) :: t()
  def from_accounts(accounts) do
    case Enum.filter(accounts, & &1.current_snapshot) do
      [] ->
        %__MODULE__{}

      accounts ->
        snapshots = Enum.map(accounts, & &1.current_snapshot)

        %__MODULE__{
          total_level: snapshots |> known(& &1.total_level) |> Enum.max(fn -> nil end),
          overall_experience: snapshots |> known(& &1.overall_experience) |> sum(),
          combat_level: accounts |> known(& &1.combat_level) |> Enum.max(fn -> nil end),
          kills: Map.new(Metric.of_kind(:boss), &{&1, kills(snapshots, &1)}),
          captured_at: snapshots |> Enum.map(& &1.captured_at) |> Enum.min(DateTime)
        }
    end
  end

  @doc "Kills of all the given bosses together, or `nil` without stats."
  @spec total_kills(t(), [String.t()]) :: non_neg_integer() | nil
  def total_kills(%__MODULE__{kills: nil}, _bosses), do: nil

  def total_kills(%__MODULE__{kills: kills}, bosses) do
    bosses |> Enum.map(&Map.get(kills, &1, 0)) |> Enum.sum()
  end

  # WOM has -1 for a boss the player is not ranked on, which takes a handful of
  # kills. As far as balancing goes, that is none.
  defp kills(snapshots, boss) do
    snapshots
    |> Enum.map(fn snapshot ->
      case get_in(snapshot.data, ["bosses", boss, "kills"]) do
        kills when is_integer(kills) and kills > 0 -> kills
        _unranked -> 0
      end
    end)
    |> Enum.sum()
  end

  defp known(records, field), do: records |> Enum.map(field) |> Enum.reject(&is_nil/1)

  defp sum([]), do: nil
  defp sum(values), do: Enum.sum(values)
end
