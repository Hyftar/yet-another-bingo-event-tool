defmodule YabetWeb.InvitationHTML do
  @moduledoc """
  Pages rendered by `YabetWeb.InvitationController`.
  """
  use YabetWeb, :html

  @doc "The form that turns an invitation token into an account."
  def new(assigns) do
    ~H"""
    <Layouts.Landing.shell flash={@flash}>
      <section class="px-4 py-20 sm:px-6 lg:px-8">
        <div class="mx-auto max-w-sm">
          <.header>
            {dgettext("auth", "Accept your invitation")}
            <:subtitle>
              {dgettext("auth", "Pick a username and a password. That is the whole account.")}
            </:subtitle>
          </.header>

          <div :if={@error} class="alert alert-error mt-6">
            <.icon name="hero-exclamation-circle" class="size-5" />
            <span>{@error}</span>
          </div>

          <.form
            :let={f}
            for={%{}}
            as={:admin}
            action={~p"/invite/#{@token}"}
            class="mt-6 space-y-4"
          >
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
              autocomplete="new-password"
              required
            />
            <.input
              field={f[:password_confirmation]}
              type="password"
              label={dgettext("auth", "Confirm password")}
              autocomplete="new-password"
              required
            />
            <.button variant="primary" class="btn btn-primary w-full">
              {dgettext("auth", "Create my account")}
            </.button>
          </.form>

          <p class="mt-6 text-center text-xs text-base-content/50">
            {dgettext("auth", "This link works once, and only for the account you create now.")}
          </p>
        </div>
      </section>
    </Layouts.Landing.shell>
    """
  end

  @doc "Shown for a token that has expired, been used, or never existed."
  def unusable(assigns) do
    ~H"""
    <Layouts.Landing.shell flash={@flash}>
      <section class="px-4 py-20 sm:px-6 lg:px-8">
        <div class="mx-auto max-w-md text-center">
          <.icon name="hero-link-slash" class="mx-auto size-10 text-base-content/30" />
          <h1 class="mt-4 text-2xl font-semibold tracking-tight">
            {dgettext("auth", "Invitation")}
          </h1>
          <p class="mt-3 text-base-content/70">{@message}</p>
          <p class="mt-6 text-sm text-base-content/60">
            {dgettext("auth", "Ask an admin to send you a new one.")}
          </p>
          <.link navigate={~p"/"} class="btn btn-ghost mt-8">
            {dgettext("auth", "Back to the start")}
          </.link>
        </div>
      </section>
    </Layouts.Landing.shell>
    """
  end
end
