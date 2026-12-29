defmodule YabetWeb.BingoComponents.CompetitionFields do
  @moduledoc """
  The Wise Old Man competition of an event: its id and its verification code.

  A saved code is never sent to the browser, so the field starts out blank and leaving it
  so keeps what is saved. See `YabetWeb.EventParams`.
  """
  use Phoenix.Component
  use Gettext, backend: YabetWeb.Gettext

  import YabetWeb.CoreComponents, only: [input: 1]

  attr :form, Phoenix.HTML.Form, required: true
  attr :code_saved?, :boolean, required: true

  def competition_fields(assigns) do
    ~H"""
    <p class="mt-4 mb-2 text-sm text-base-content/70">
      {dgettext(
        "events",
        "The Wise Old Man competition that metric goals are read from. With its verification code, its players are refreshed twice an hour while the event is played."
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
      <div>
        <%!-- Not a password field: a browser would offer the admin's own password for it. --%>
        <.input
          field={@form[:wom_verification_code]}
          type="text"
          maxlength="100"
          autocomplete="off"
          spellcheck="false"
          placeholder={
            if @code_saved?,
              do: dgettext("events", "Saved. Type a new one to replace it"),
              else: "123-456-789"
          }
          label={dgettext("events", "Verification code")}
        />
        <.input
          :if={@code_saved?}
          field={@form[:remove_wom_verification_code]}
          type="checkbox"
          label={dgettext("events", "Remove the saved code")}
        />
      </div>
    </div>
    """
  end
end
