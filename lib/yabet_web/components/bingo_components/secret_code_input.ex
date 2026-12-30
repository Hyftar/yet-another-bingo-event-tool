defmodule YabetWeb.BingoComponents.SecretCodeInput do
  @moduledoc """
  The input of a Wise Old Man verification code, with a checkbox to remove a saved one.

  A saved code is never sent to the browser, so the field starts out blank and leaving it
  so keeps what is saved. See `YabetWeb.EventParams`.
  """
  use Phoenix.Component
  use Gettext, backend: YabetWeb.Gettext

  import YabetWeb.CoreComponents, only: [input: 1]

  attr :field, Phoenix.HTML.FormField, required: true
  attr :remove_field, Phoenix.HTML.FormField, required: true
  attr :saved?, :boolean, required: true
  attr :label, :string, required: true

  def secret_code_input(assigns) do
    ~H"""
    <div>
      <%!-- Not a password field: a browser would offer the admin's own password for it. --%>
      <.input
        field={@field}
        type="text"
        maxlength="100"
        autocomplete="off"
        spellcheck="false"
        placeholder={
          if @saved?,
            do: dgettext("events", "Saved. Type a new one to replace it"),
            else: "123-456-789"
        }
        label={@label}
      />
      <.input
        :if={@saved?}
        field={@remove_field}
        type="checkbox"
        label={dgettext("events", "Remove the saved code")}
      />
    </div>
    """
  end
end
