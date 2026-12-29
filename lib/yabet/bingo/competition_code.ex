defmodule Yabet.Bingo.CompetitionCode do
  @moduledoc """
  The verification code of an event's Wise Old Man competition, decrypted.

  Whoever has it can edit the competition, so it is only read to be sent to Wise Old Man:
  never log it, show it, or put it in a job's arguments.
  """

  alias Yabet.Bingo.Event

  @spec fetch(Event.t()) :: {:ok, String.t()} | {:error, :no_code | :unreadable_code}
  def fetch(event) do
    case Ash.load(event, :wom_verification_code) do
      {:ok, %{wom_verification_code: nil}} -> {:error, :no_code}
      {:ok, %{wom_verification_code: code}} -> {:ok, code}
      {:error, _reason} -> {:error, :unreadable_code}
    end
  rescue
    # What decrypting with another key than it was saved with comes to.
    _error -> {:error, :unreadable_code}
  end
end
