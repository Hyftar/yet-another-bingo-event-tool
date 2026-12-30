defmodule YabetWeb.BingoComponents.PlayerDetails do
  @moduledoc """
  One player of `Yabet.Bingo.PlayerDirectory`, with every account they have played on.
  """
  use Phoenix.Component
  use Gettext, backend: YabetWeb.Gettext

  import YabetWeb.BingoComponents.PlayerAccount, only: [player_account: 1]
  import YabetWeb.CoreComponents, only: [icon: 1]

  alias Phoenix.LiveView.JS

  attr :player, :map, required: true
  attr :name_changes, :map, required: true, doc: "by account id, see `player_account/1`"
  attr :form, :map, default: nil, doc: "`:account_id`, `:name` and `:error` of the open form"
  attr :submitting?, :boolean, required: true
  attr :timezone, :string, required: true
  attr :close, :string, required: true
  attr :path_to, :any, required: true, doc: "the path that opens the player with a Discord id"

  # The focus and the order in the markup are as in the details of an item.
  def player_details(assigns) do
    ~H"""
    <aside
      id="player-details"
      class="card border border-base-300 bg-base-100 lg:sticky lg:top-4 lg:order-last lg:max-h-[calc(100dvh-2rem)] lg:overflow-y-auto"
    >
      <div
        id={"player-#{@player.discord_user_id}"}
        tabindex="-1"
        phx-mounted={JS.focus()}
        class="card-body gap-4 p-4 outline-none sm:p-6"
      >
        <div class="flex items-start gap-3">
          <div class="min-w-0 flex-1">
            <h2 class="text-lg leading-tight font-semibold break-words">
              {@player.discord_username || dgettext("players", "Unknown Discord name")}
            </h2>
            <p class="text-xs text-base-content/60 tabular-nums">
              {dgettext("players", "Discord ID %{id}", id: @player.discord_user_id)}
            </p>
          </div>
          <.link
            id="close-player"
            patch={@close}
            phx-click={JS.focus(to: "#player-count")}
            class="btn btn-ghost btn-xs btn-square"
            aria-label={dgettext("players", "Close")}
          >
            <.icon name="hero-x-mark" class="size-4" />
          </.link>
        </div>

        <.player_account
          :for={match <- @player.matches}
          match={match}
          changes={@name_changes[match.account.id] || :loading}
          form={@form && @form.account_id == match.account.id && @form}
          submitting?={@submitting?}
          timezone={@timezone}
          path_to={@path_to}
        />

        <p :if={@player.matches == []} id="no-accounts" class="text-sm text-base-content/70">
          {dgettext(
            "players",
            "No account on record. One that somebody else has registered since is listed under them, and accounts unregistered before this page existed were not kept."
          )}
        </p>
      </div>
    </aside>
    """
  end
end
