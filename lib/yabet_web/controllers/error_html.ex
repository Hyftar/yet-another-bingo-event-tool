defmodule YabetWeb.ErrorHTML do
  @moduledoc """
  This module is invoked by your endpoint in case of errors on HTML requests.

  See config/config.exs.
  """
  use YabetWeb, :html

  # To customize an error page, add a function component with a `~H` sigil -- say
  # `not_found/1` -- and a `render/2` clause above the catch-all that calls it.
  # Templates in this project are always sigils rather than files, so there is no
  # `embed_templates/1` call here to uncomment.
  #
  # TODO: when those pages exist, put their copy through `dgettext("errors", ...)`
  # -- the same domain `translate_error/1` in `core_components.ex` already uses.

  # The default is to render a plain text page based on
  # the template name. For example, "404.html" becomes
  # "Not Found".
  def render(template, _assigns) do
    Phoenix.Controller.status_message_from_template(template)
  end
end
