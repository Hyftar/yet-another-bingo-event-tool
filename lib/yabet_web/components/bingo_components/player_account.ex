defmodule YabetWeb.BingoComponents.PlayerAccount do
  @moduledoc """
  An OSRS account of a player: the names it has had, the events it was registered for,
  and the renames Wise Old Man has been told about.

  Sends `rename-account` and `cancel-rename` to open and close the form, with
  `account`, then `edit-rename` and `submit-rename` with `account_id` and `new_name`.
  `check-renames` reads the renames again.
  """
  use Phoenix.Component
  use Gettext, backend: YabetWeb.Gettext
  use YabetWeb, :verified_routes

  import Yabet.Utils.DateTime
  import YabetWeb.CoreComponents, only: [icon: 1]

  attr :match, :map, required: true, doc: "of `Yabet.Bingo.PlayerDirectory`"

  attr :changes, :any,
    required: true,
    doc: "`:loading`, `:error`, or a list of `Yabet.Osrs.NameChanges`"

  attr :form, :any, default: nil, doc: "`:name` and `:error`, when it is open"
  attr :submitting?, :boolean, required: true
  attr :timezone, :string, required: true
  attr :path_to, :any, required: true, doc: "the path that opens the player with a Discord id"

  def player_account(assigns) do
    account = assigns.match.account
    assigns = assign(assigns, account: account, past_names: past_names(account))

    ~H"""
    <section
      id={"account-#{@account.id}"}
      tabindex="-1"
      class="space-y-3 rounded-box border border-base-300 p-3 text-sm outline-none"
    >
      <div class="flex items-center justify-between gap-3">
        <h3 class="min-w-0 truncate text-base font-medium">{@account.display_name}</h3>
        <.link
          href={"https://wiseoldman.net/players/#{URI.encode(@account.username, &URI.char_unreserved?/1)}"}
          target="_blank"
          rel="noopener noreferrer"
          class="link link-hover inline-flex shrink-0 items-center gap-1 text-xs"
        >
          Wise Old Man <.icon name="hero-arrow-top-right-on-square" class="size-3" />
        </.link>
      </div>

      <div :if={@past_names != []} class="account-names">
        <h4 class="text-xs text-base-content/60">{dgettext("players", "Used to be called")}</h4>
        <ul>
          <li :for={name <- @past_names} class="flex justify-between gap-3">
            <span class="min-w-0 truncate">{name.display_name}</span>
            <span class="shrink-0 text-base-content/60">
              {dgettext("players", "until %{date}", date: format_date(name.valid_to, @timezone))}
            </span>
          </li>
        </ul>
      </div>

      <div class="account-registrations">
        <h4 class="text-xs text-base-content/60">{dgettext("players", "Registered for")}</h4>
        <ul class="space-y-1">
          <li :for={registration <- @match.registrations} class="flex justify-between gap-3">
            <.link
              navigate={~p"/app/events/#{registration.event_id}"}
              class="link link-hover min-w-0 truncate"
            >
              {registration.event_name}
            </.link>
            <span class="shrink-0 text-right text-base-content/60">
              {format_date(registration.registered_at, @timezone)}
              <span :if={registration.removed_at} class="block text-xs">
                {dgettext("players", "Unregistered %{date}",
                  date: format_date(registration.removed_at, @timezone)
                )}
              </span>
            </span>
          </li>
        </ul>
      </div>

      <p :if={@match.others != []} class="account-others rounded-field bg-warning/15 px-3 py-2">
        {dgettext("players", "Has also been registered by")}
        <span :for={{other, index} <- Enum.with_index(@match.others)}>
          <span :if={index > 0} aria-hidden="true">&middot;</span>
          <.link patch={@path_to.(other.discord_user_id)} class="link">
            {other.discord_username || other.discord_user_id}
          </.link>
        </span>
      </p>

      <div class="account-changes space-y-2 border-t border-base-200 pt-3">
        <div class="flex items-center justify-between gap-3">
          <h4 class="text-xs text-base-content/60">
            {dgettext("players", "Name changes on Wise Old Man")}
          </h4>
          <button
            type="button"
            aria-disabled={@changes == :loading && "true"}
            phx-click="check-renames"
            class="btn btn-ghost btn-xs"
          >
            <.icon name="hero-arrow-path" class="size-3" /> {dgettext("players", "Check again")}
          </button>
        </div>

        <div role="status">
          <p :if={@changes == :loading} class="text-base-content/60">
            <span class="loading loading-spinner loading-xs" aria-hidden="true"></span>
            {dgettext("players", "Asking Wise Old Man")}
          </p>
          <p :if={@changes == :error} class="text-error">
            {dgettext("players", "Wise Old Man could not be asked. Try again in a minute.")}
          </p>
          <p :if={@changes == []} class="text-base-content/60">
            {dgettext("players", "None have been reported.")}
          </p>
        </div>
        <ul :if={is_list(@changes) and @changes != []} class="space-y-2">
          <li :for={change <- @changes} id={"name-change-#{change.id}"}>
            <div class="flex items-center justify-between gap-3">
              <span class="min-w-0 break-words">
                {change.old_name}
                <.icon name="hero-arrow-right" class="size-3" />
                <span class="sr-only">{dgettext("players", "to")}</span>
                {change.new_name}
              </span>
              <span class={["badge badge-sm shrink-0", badge(change.status)]}>
                {status(change.status)}
              </span>
            </div>
            <p class="text-xs text-base-content/60">
              <span :if={change.submitted_at}>{format_date(change.submitted_at, @timezone)}</span>
              <span :if={change.status != :approved && reason(change.reason)}>
                &middot; {reason(change.reason)}
              </span>
            </p>
          </li>
        </ul>

        <button
          :if={!@form}
          type="button"
          phx-click="rename-account"
          phx-value-account={@account.id}
          class="btn btn-sm"
        >
          {dgettext("players", "Report a name change")}
        </button>

        <form
          :if={@form}
          id={"rename-account-#{@account.id}"}
          phx-change="edit-rename"
          phx-submit="submit-rename"
          phx-remove={Phoenix.LiveView.JS.focus(to: "#account-#{@account.id}")}
          class="space-y-2"
        >
          <input type="hidden" name="account_id" value={@account.id} />
          <label class="block">
            <span class="mb-1 block">
              {dgettext("players", "New name of %{name}", name: @account.display_name)}
            </span>
            <input
              id={"new-name-#{@account.id}"}
              name="new_name"
              value={@form.name}
              required
              maxlength="12"
              autocomplete="off"
              phx-mounted={Phoenix.LiveView.JS.focus()}
              aria-invalid={@form.error && "true"}
              aria-describedby={"rename-help-#{@account.id}"}
              class={["input input-sm w-full", @form.error && "input-error"]}
            />
          </label>
          <p :if={@form.error} role="alert" class="rename-error text-error">{@form.error}</p>
          <p id={"rename-help-#{@account.id}"} class="text-xs text-base-content/60">
            {dgettext(
              "players",
              "This goes to Wise Old Man, where everybody can see it, and cannot be taken back. Only report a name the player already has in the game."
            )}
          </p>
          <div class="flex gap-2">
            <button class="btn btn-primary btn-sm" disabled={@submitting?}>
              {dgettext("players", "Send to Wise Old Man")}
            </button>
            <button type="button" phx-click="cancel-rename" class="btn btn-ghost btn-sm">
              {dgettext("players", "Cancel")}
            </button>
          </div>
        </form>
      </div>
    </section>
    """
  end

  defp past_names(account), do: Enum.filter(account.names, & &1.valid_to)

  defp status(:pending), do: dgettext("players", "Pending")
  defp status(:approved), do: dgettext("players", "Approved")
  defp status(:denied), do: dgettext("players", "Denied")

  defp badge(:pending), do: "badge-warning"
  defp badge(:approved), do: "badge-success"
  defp badge(:denied), do: "badge-error"

  # What WOM's own review found. It may come up with others.
  defp reason("manual_review"), do: dgettext("players", "Turned down by a moderator")

  defp reason("old_stats_cannot_be_found") do
    dgettext("players", "It has no stats under the old name")
  end

  defp reason("new_name_not_on_the_hiscores") do
    dgettext("players", "The new name is not on the hiscores")
  end

  defp reason("negative_gains"), do: dgettext("players", "The new name has lower stats")

  defp reason("transition_period_too_long") do
    dgettext("players", "Too long since the old name was updated, so a moderator has to look")
  end

  defp reason("excessive_gains") do
    dgettext("players", "The new name has gained a lot, so a moderator has to look")
  end

  defp reason("total_level_too_low") do
    dgettext("players", "The total level is low, so a moderator has to look")
  end

  defp reason(_unknown), do: nil
end
