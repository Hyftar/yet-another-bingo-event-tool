defmodule YabetWeb.BingoComponents.StatusBadge do
  @moduledoc """
  A badge naming an event's lifecycle state.

  Copy goes through the `bingo` gettext domain: a status is shared vocabulary,
  not the wording of any one page.
  """
  use Phoenix.Component
  use Gettext, backend: YabetWeb.Gettext

  @doc """
  Renders the badge for `status`.

  TODO: keep the clauses of `label/1` in sync with the `:status` attribute on the
  future `Yabet.Bingo.Event` resource. An Ash enum type would let this read the
  values instead of hard-coding them.
  """
  attr :status, :atom, required: true

  def status_badge(assigns) do
    assigns =
      assign(
        assigns,
        label: label(assigns.status),
        badge_class: badge_class(assigns.status)
      )

    ~H"""
    <span class={["badge badge-sm shrink-0 whitespace-nowrap", @badge_class]}>{@label}</span>
    """
  end

  # Translated at call time rather than held in a module attribute, so switching
  # locale mid-session picks up the new wording.
  defp label(:draft), do: dgettext("bingo", "Draft")
  defp label(:open), do: dgettext("bingo", "Open for registration")
  defp label(:running), do: dgettext("bingo", "Running")
  defp label(:finished), do: dgettext("bingo", "Finished")
  defp label(_other), do: dgettext("bingo", "Unknown")

  defp badge_class(:draft), do: "badge-ghost"
  defp badge_class(:open), do: "badge-info"
  defp badge_class(:running), do: "badge-success"
  defp badge_class(:finished), do: "badge-neutral"
  defp badge_class(_other), do: "badge-ghost"
end
