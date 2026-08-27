defmodule YabetWeb.SessionHTML do
  @moduledoc """
  Pages rendered by `YabetWeb.SessionController`.
  """
  use YabetWeb, :html

  @doc "The sign-in form. Reachable only while signed out."
  def new(assigns) do
    ~H"""
    <Layouts.Landing.shell flash={@flash}>
      <section class="px-4 py-20 sm:px-6 lg:px-8">
        <div class="mx-auto max-w-sm">
          <.header>
            {dgettext("auth", "Sign in")}
            <:subtitle>
              {dgettext("auth", "Organiser accounts only. Players do not need one.")}
            </:subtitle>
          </.header>

          <div :if={@error} class="alert alert-error mt-6">
            <.icon name="hero-exclamation-circle" class="size-5" />
            <span>{@error}</span>
          </div>

          <.form :let={f} for={%{}} as={:admin} action={~p"/log-in"} class="mt-6 space-y-4">
            <.input
              field={f[:username]}
              type="text"
              label={dgettext("auth", "Username")}
              value={@username}
              autocomplete="username"
              required
              autofocus
            />
            <.input
              field={f[:password]}
              type="password"
              label={dgettext("auth", "Password")}
              autocomplete="current-password"
              required
            />
            <.button variant="primary" class="btn btn-primary w-full">
              {dgettext("auth", "Sign in")}
            </.button>
          </.form>

          <p class="mt-6 text-center text-xs text-base-content/50">
            {dgettext(
              "auth",
              "There is no sign-up. Accounts are created from an invitation sent by an existing admin."
            )}
          </p>
        </div>
      </section>
    </Layouts.Landing.shell>
    """
  end
end
