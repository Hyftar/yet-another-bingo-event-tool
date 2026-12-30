defmodule Yabet.Bingo.CompetitionCode do
  @moduledoc """
  The verification codes of an event's Wise Old Man competition and of the group it is to
  be created under, decrypted.

  Whoever has one can edit the competition, or the whole group, so they are only read to
  be sent to Wise Old Man: never log one, show it, or put it in a job's arguments.
  """

  alias Yabet.Bingo.Event

  @type result :: {:ok, String.t()} | {:error, :no_code | :unreadable_code}

  @spec fetch(Event.t()) :: result()
  def fetch(event), do: decrypt(event, :wom_verification_code)

  @spec fetch_group(Event.t()) :: result()
  def fetch_group(event), do: decrypt(event, :wom_group_verification_code)

  @doc """
  The code of the competition the app created, which the settings form cannot get at. WOM
  only ever gives it once, so this is what there is when the other one is overwritten.
  """
  @spec fetch_created(Event.t()) :: result()
  def fetch_created(event), do: decrypt(event, :wom_created_verification_code)

  defp decrypt(event, key) do
    case Ash.load(event, key) do
      {:ok, %{^key => nil}} -> {:error, :no_code}
      {:ok, %{^key => code}} -> {:ok, code}
      {:error, _reason} -> {:error, :unreadable_code}
    end
  rescue
    # What decrypting with another key than it was saved with comes to.
    _error -> {:error, :unreadable_code}
  end
end
