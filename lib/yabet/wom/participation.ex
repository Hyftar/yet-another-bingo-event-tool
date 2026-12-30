defmodule Yabet.WOM.Participation do
  @moduledoc """
  Reads one of the `"participations"` in a competition's details.
  """

  @doc """
  What the participant gained in `metric`, which has to be one the details were asked for.

  Without a figure this is an error and not zero: a zero is what WOM says of somebody who
  has not gained anything, and anything else means its answer is not what we expect.
  """
  @spec gained(map(), atom() | String.t()) ::
          {:ok, number()} | {:error, {:missing_gains, String.t()}}
  def gained(participation, metric) do
    metric = to_string(metric)

    # Asked for several metrics, WOM adds a "total" to them, so the first is not the one.
    with deltas when is_list(deltas) <- participation["deltas"],
         %{"values" => %{"gained" => gained}} when is_number(gained) <-
           Enum.find(deltas, &(&1["metric"] == metric)) do
      {:ok, gained}
    else
      _missing -> {:error, {:missing_gains, metric}}
    end
  end
end
