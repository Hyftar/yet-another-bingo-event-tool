defmodule YabetWeb.BingoComponents.CompetitionFields do
  @moduledoc """
  The Wise Old Man settings of an event: the clan its competition is created under, and
  the competition itself, each with its verification code.
  """
  use Phoenix.Component
  use Gettext, backend: YabetWeb.Gettext

  import YabetWeb.BingoComponents.SecretCodeInput, only: [secret_code_input: 1]
  import YabetWeb.CoreComponents, only: [input: 1]

  attr :form, Phoenix.HTML.Form, required: true
  attr :code_saved?, :boolean, required: true
  attr :group_code_saved?, :boolean, required: true

  def competition_fields(assigns) do
    ~H"""
    <p class="mt-4 mb-2 text-sm text-base-content/70">
      {dgettext(
        "events",
        "The clan on Wise Old Man that the event's competition is created under. Optional: without one, the competition belongs to nobody."
      )}
    </p>
    <div class="grid gap-x-4 gap-y-2 sm:grid-cols-2">
      <.input
        field={@form[:wom_group_id]}
        type="number"
        min="1"
        step="1"
        label={dgettext("events", "Wise Old Man clan ID")}
      />
      <.secret_code_input
        field={@form[:wom_group_verification_code]}
        remove_field={@form[:remove_wom_group_verification_code]}
        saved?={@group_code_saved?}
        label={dgettext("events", "Clan verification code")}
      />
    </div>

    <p class="mt-4 mb-2 text-sm text-base-content/70">
      {dgettext(
        "events",
        "The Wise Old Man competition that metric goals are read from. Both are filled in when it is created from the event's settings. With its verification code, its players are refreshed twice an hour while the event is played."
      )}
    </p>
    <div class="grid gap-x-4 gap-y-2 sm:grid-cols-2">
      <.input
        field={@form[:wom_competition_id]}
        type="number"
        min="1"
        step="1"
        label={dgettext("events", "Wise Old Man competition ID")}
      />
      <.secret_code_input
        field={@form[:wom_verification_code]}
        remove_field={@form[:remove_wom_verification_code]}
        saved?={@code_saved?}
        label={dgettext("events", "Verification code")}
      />
    </div>
    """
  end
end
