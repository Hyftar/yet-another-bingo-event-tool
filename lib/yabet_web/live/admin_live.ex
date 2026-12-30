defmodule YabetWeb.AdminLive do
  @moduledoc """
  Managing who can get in: the admin list, invitations, and deleting your own
  account.

  There is no "add admin" form, because there is no way to create an account
  directly. Inviting is the only route, and the link it produces is shown exactly
  once -- the token is stored hashed, so nothing can display it again afterwards.
  """

  use YabetWeb, :live_view

  alias Yabet.Accounts

  import Yabet.Utils.Form

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    socket
    |> assign(:page_title, dgettext("admins", "Admins"))
    |> assign(:fresh_invite_url, nil)
    |> assign(:confirming_delete?, false)
    |> load_admins()
    |> load_invitations()
    |> wrap(:ok)
  end

  @impl Phoenix.LiveView
  def handle_event("invite", %{"note" => note}, socket) do
    case Accounts.issue_invitation(%{note: blank_to_nil(note)},
           actor: socket.assigns.current_user
         ) do
      {:ok, invitation} ->
        socket
        |> assign(:fresh_invite_url, invite_url(invitation))
        |> load_invitations()
        |> wrap(:noreply)

      {:error, _reason} ->
        socket
        |> put_flash(:error, dgettext("admins", "Could not create an invitation."))
        |> wrap(:noreply)
    end
  end

  def handle_event("dismiss-invite", _params, socket) do
    {:noreply, assign(socket, :fresh_invite_url, nil)}
  end

  def handle_event("revoke", %{"id" => id}, socket) do
    actor = socket.assigns.current_user

    with {:ok, invitation} <- Accounts.get_invitation(id, actor: actor),
         :ok <- Accounts.revoke_invitation(invitation, actor: actor) do
      socket
      |> put_flash(:info, dgettext("admins", "Invitation revoked."))
      |> load_invitations()
      |> wrap(:noreply)
    else
      _error ->
        socket
        |> put_flash(:error, dgettext("admins", "Could not revoke that."))
        |> wrap(:noreply)
    end
  end

  def handle_event("confirm-delete", _params, socket) do
    socket
    |> assign(:confirming_delete?, true)
    |> wrap(:noreply)
  end

  def handle_event("cancel-delete", _params, socket) do
    socket
    |> assign(:confirming_delete?, false)
    |> wrap(:noreply)
  end

  def handle_event("delete-account", _params, socket) do
    actor = socket.assigns.current_user

    case Accounts.delete_account(actor, actor: actor) do
      :ok ->
        socket
        |> redirect(to: ~p"/")
        |> wrap(:noreply)

      {:error, error} ->
        socket
        |> assign(:confirming_delete?, false)
        |> put_flash(:error, delete_error(error))
        |> wrap(:noreply)
    end
  end

  defp load_invitations(socket) do
    case Accounts.list_pending_invitations(actor: socket.assigns.current_user) do
      {:ok, invitations} -> invitations
      {:error, _reason} -> []
    end
    |> then(fn invitations -> assign(socket, pending_invitations: invitations) end)
  end

  defp invite_url(invitation) do
    url(~p"/invite/#{invitation.__metadata__.token}")
  end

  defp delete_error(%Ash.Error.Invalid{errors: errors}) do
    Enum.map_join(errors, " ", fn
      %{message: message} when is_binary(message) -> message
      _error -> dgettext("admins", "That did not work.")
    end)
  end

  defp delete_error(_other), do: dgettext("admins", "That did not work.")

  defp load_admins(socket) do
    case Accounts.list_admins(actor: socket.assigns.current_user) do
      {:ok, admins} ->
        admins
        |> Enum.sort_by(& &1.inserted_at)
        |> then(fn admins -> assign(socket, admins: admins) end)

      {:error, reason} ->
        {:error, reason}
    end
  end

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <Layouts.Admin.shell flash={@flash} current_user={@current_user} active={:admins}>
      <.header>
        {dgettext("admins", "Admins")}
        <:subtitle>
          {dgettext(
            "admins",
            "Everyone who can sign in. Invite-only, so this list only grows by invitation."
          )}
        </:subtitle>
      </.header>

      <%!-- The one and only chance to copy the link. --%>
      <div :if={@fresh_invite_url} class="alert alert-success items-start">
        <.icon name="hero-link" class="size-5" />
        <div class="min-w-0 flex-1 space-y-2">
          <p class="font-medium">
            {dgettext(
              "admins",
              "Send this link to the new admin. It works once, and is shown only once."
            )}
          </p>
          <.copy_link
            id="invite-link"
            url={@fresh_invite_url}
            label={dgettext("admins", "Invitation link")}
          />
        </div>
        <button type="button" phx-click="dismiss-invite" class="btn btn-ghost btn-sm">
          {dgettext("admins", "Done")}
        </button>
      </div>

      <section class="space-y-4">
        <h2 class="text-lg font-semibold tracking-tight">
          {dgettext("admins", "Invite an admin")}
        </h2>
        <p class="text-sm text-base-content/70">
          {dgettext(
            "admins",
            "Creates a link for you to send however you like. It lets one person choose a username and password within seven days. No email address is needed."
          )}
        </p>

        <form phx-submit="invite" class="flex flex-col gap-3 sm:flex-row sm:items-end">
          <div class="flex-1">
            <label for="invite-note" class="label">
              <span class="label-text">{dgettext("admins", "Who is it for? (optional)")}</span>
            </label>
            <input
              id="invite-note"
              type="text"
              name="note"
              maxlength="100"
              placeholder={dgettext("admins", "A name, so you remember later")}
              class="input input-bordered w-full"
            />
          </div>
          <.button variant="primary" class="btn btn-primary">
            <.icon name="hero-link" class="size-4" />
            {dgettext("admins", "Create invite link")}
          </.button>
        </form>
      </section>

      <section class="space-y-4">
        <h2 class="text-lg font-semibold tracking-tight">
          {dgettext("admins", "Accounts")}
        </h2>

        <ul class="divide-y divide-base-200 rounded-box border border-base-300">
          <li :for={admin <- @admins} class="flex items-center justify-between gap-4 px-4 py-3">
            <div class="min-w-0">
              <p class="truncate font-medium">
                {admin.username}
                <span :if={admin.id == @current_user.id} class="badge badge-ghost badge-sm ml-2">
                  {dgettext("admins", "you")}
                </span>
              </p>
              <p class="text-xs text-base-content/60">
                {dgettext("admins", "Joined %{date}",
                  date: format_datetime(admin.inserted_at, @timezone)
                )}
              </p>
            </div>
          </li>
        </ul>
      </section>

      <section :if={@pending_invitations != []} class="space-y-4">
        <h2 class="text-lg font-semibold tracking-tight">
          {dgettext("admins", "Pending invitations")}
        </h2>

        <ul class="divide-y divide-base-200 rounded-box border border-base-300">
          <li
            :for={invitation <- @pending_invitations}
            class="flex items-center justify-between gap-4 px-4 py-3"
          >
            <div class="min-w-0">
              <p class="truncate font-medium">
                {invitation.note || dgettext("admins", "No note")}
              </p>
              <p class="text-xs text-base-content/60">
                {dgettext("admins", "Expires %{date}",
                  date: format_datetime(invitation.expires_at, @timezone)
                )}
              </p>
            </div>
            <button
              type="button"
              phx-click="revoke"
              phx-value-id={invitation.id}
              class="btn btn-ghost btn-sm"
            >
              {dgettext("admins", "Revoke")}
            </button>
          </li>
        </ul>
      </section>

      <section class="space-y-4">
        <h2 class="text-lg font-semibold tracking-tight text-error">
          {dgettext("admins", "Delete my account")}
        </h2>

        <div class="card border border-error/40 bg-base-100">
          <div class="card-body gap-4">
            <p class="text-sm text-base-content/70">
              {dgettext(
                "admins",
                "This removes your own account and signs you out. Events, teams and submissions are untouched. It cannot be undone, and only another admin can invite you back."
              )}
            </p>

            <p :if={length(@admins) <= 1} class="text-sm font-medium text-warning">
              {dgettext(
                "admins",
                "You are the only admin. Invite someone else first, or nobody would be able to sign in."
              )}
            </p>

            <div :if={!@confirming_delete?} class="card-actions justify-end">
              <button
                type="button"
                phx-click="confirm-delete"
                disabled={length(@admins) <= 1}
                class="btn btn-error btn-outline btn-sm"
              >
                {dgettext("admins", "Delete my account")}
              </button>
            </div>

            <div :if={@confirming_delete?} class="card-actions items-center justify-end gap-3">
              <span class="text-sm font-medium">
                {dgettext("admins", "Really delete it?")}
              </span>
              <button type="button" phx-click="cancel-delete" class="btn btn-ghost btn-sm">
                {dgettext("admins", "Keep it")}
              </button>
              <button type="button" phx-click="delete-account" class="btn btn-error btn-sm">
                {dgettext("admins", "Yes, delete it")}
              </button>
            </div>
          </div>
        </div>
      </section>
    </Layouts.Admin.shell>
    """
  end
end
