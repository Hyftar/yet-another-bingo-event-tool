defmodule YabetWeb.BingoComponents.GpAmount do
  @moduledoc """
  An amount of gp the way the game writes it: `600K`, `30M`.

  Takes what a form holds as well as a stored amount, so it can sit under an input
  and follow what is being typed. It renders nothing while that is not an amount.
  The exact figure is in the tooltip, since the short one is rounded.
  """
  use Phoenix.Component
  use Gettext, backend: YabetWeb.Gettext

  alias Yabet.Utils.Gp

  @doc """
  ## Examples

      <.gp_amount value={@event.prize_pool} />
      <.gp_amount value={@form[:prize_pool].value} />

  """
  attr :value, :any, required: true, doc: "an integer, or the text of one"
  attr :class, :any, default: nil
  attr :rest, :global

  def gp_amount(assigns) do
    assigns = assign(assigns, :amount, amount(assigns.value))

    ~H"""
    <span
      :if={@amount}
      title={dgettext("bingo", "%{amount} gp", amount: grouped(@amount))}
      class={["text-sm font-semibold tabular-nums", colour(@amount), @class]}
      {@rest}
    >
      {dgettext("bingo", "%{amount} gp", amount: Gp.format(@amount))}
    </span>
    """
  end

  defp amount(value) when is_integer(value) and value >= 0, do: value

  defp amount(value) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {amount, ""} when amount >= 0 -> amount
      _not_an_amount -> nil
    end
  end

  defp amount(_value), do: nil

  defp grouped(amount) do
    amount |> Integer.to_string() |> String.replace(~r/\B(?=(\d{3})+$)/, " ")
  end

  # The game's own bands for a stack of coins: yellow, then white from 100K, then
  # green from 10M. White is the text colour here, so it also reads on light, and
  # the theme's own success and warning are too pale for text this small.
  defp colour(amount) when amount >= 10_000_000, do: "text-emerald-700 dark:text-emerald-400"
  defp colour(amount) when amount >= 100_000, do: "text-base-content"
  defp colour(_amount), do: "text-amber-700 dark:text-amber-400"
end
