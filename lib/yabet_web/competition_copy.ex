defmodule YabetWeb.CompetitionCopy do
  @moduledoc """
  Puts in words why a Wise Old Man competition could not be created, updated or deleted.
  """

  use Gettext, backend: YabetWeb.Gettext

  @doc "Takes a `t:Yabet.Bingo.CompetitionProblem.t/0`."
  @spec explain(map()) :: String.t()
  def explain(%{"kind" => "missing_dates"}) do
    dgettext("events", "The event needs a start and an end date first.")
  end

  def explain(%{"kind" => "over"}), do: dgettext("events", "The event is over.")

  def explain(%{"kind" => "no_players"}) do
    dgettext(
      "events",
      "Wise Old Man does not take teams without players. Put at least one player on a team first."
    )
  end

  def explain(%{"kind" => "no_group_code"}) do
    dgettext("events", "The verification code of the clan is missing. Add it under Settings.")
  end

  def explain(%{"kind" => "no_code"}) do
    dgettext(
      "events",
      "The verification code of the competition is missing. Add it under Settings."
    )
  end

  def explain(%{"kind" => "unreadable_code"}) do
    dgettext(
      "events",
      "The saved verification code cannot be read anymore. Enter it again under Settings."
    )
  end

  def explain(%{"kind" => "wrong_code"}) do
    dgettext(
      "events",
      "Wise Old Man says the verification code is not the right one. For a competition of a clan, it is the code of the clan."
    )
  end

  def explain(%{"kind" => "no_group"}) do
    dgettext("events", "Wise Old Man has no clan with that ID.")
  end

  def explain(%{"kind" => "gone"}) do
    dgettext(
      "events",
      "The competition is no longer on Wise Old Man. Delete it here as well to create another."
    )
  end

  def explain(%{"kind" => "opted_out", "names" => [_ | _] = names}) do
    dgettext(
      "events",
      "These players asked Wise Old Man to be left out of competitions: %{names}. They have to undo that, or be taken off their team.",
      names: Enum.join(names, ", ")
    )
  end

  def explain(%{"kind" => "opted_out"}) do
    dgettext(
      "events",
      "Somebody on a team asked Wise Old Man to be left out of competitions."
    )
  end

  def explain(%{"kind" => "unrecognised", "names" => names}) do
    dgettext(
      "events",
      "Wise Old Man knows these players by another name or profile now, so their gains are not counted: %{names}. This can solve itself within the hour. If not, have them use /unregister and /register again.",
      names: Enum.join(names, ", ")
    )
  end

  def explain(%{"kind" => "maybe_created"}) do
    dgettext(
      "events",
      "Wise Old Man did not answer, so the competition may or may not have been created. Look for it there before trying again."
    )
  end

  def explain(%{"kind" => "not_saved"}) do
    dgettext("events", "The event was given another competition in the meantime.")
  end

  def explain(%{"kind" => "refused", "message" => message}) when is_binary(message) do
    dgettext("events", "Wise Old Man refused: %{message}", message: message)
  end

  def explain(_unavailable) do
    dgettext("events", "Wise Old Man did not answer. Try again later.")
  end
end
