defmodule Yabet.Bingo.CompetitionProblem do
  @moduledoc """
  Why the Wise Old Man competition of an event could not be created or kept up to date.

  Saved on the event, since the job that ran into it has no page of its own to say it on
  and nobody may be looking at the time. `YabetWeb.CompetitionCopy` puts it in words.
  """

  alias Yabet.WOM.Failure

  @type t :: %{String.t() => term()}

  # Refused by us, before asking WOM anything.
  @ours [
    :missing_dates,
    :over,
    :no_players,
    :no_code,
    :no_group_code,
    :unreadable_code,
    :not_saved,
    :maybe_created
  ]

  @doc """
  `not_found` is what it means that WOM does not know what was asked about: `:gone` for a
  competition, `:no_group` for a group.
  """
  @spec new(term(), :gone | :no_group) :: t()
  def new(reason, _not_found) when reason in @ours, do: %{"kind" => to_string(reason)}

  def new({:unrecognised, names}, _not_found), do: %{"kind" => "unrecognised", "names" => names}

  def new(reason, not_found) do
    case Failure.kind(reason) do
      :not_found -> %{"kind" => to_string(not_found)}
      :opted_out -> %{"kind" => "opted_out", "names" => Failure.opted_out(reason)}
      :refused -> %{"kind" => "refused", "message" => Failure.message(reason)}
      kind -> %{"kind" => to_string(kind)}
    end
  end
end
