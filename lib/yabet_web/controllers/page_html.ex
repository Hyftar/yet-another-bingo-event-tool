defmodule YabetWeb.PageHTML do
  @moduledoc """
  Pages rendered by `YabetWeb.PageController`.
  """
  use YabetWeb, :html

  @doc "The landing page, and the only page a visitor who is not an admin sees."
  def home(assigns) do
    ~H"""
    <Layouts.Landing.shell flash={@flash}>
      <%!-- Hero --%>
      <section class="px-4 py-8 sm:px-6 sm:py-16 lg:px-8">
        <div class="mx-auto max-w-3xl text-center">
          <h1 class="text-5xl italic ">
            {dgettext("landing", "Yet Another Bingo Event Tool")}
          </h1>
          <p class="text-sm font-semibold uppercase tracking-widest text-primary">
            {dgettext("landing", "Old School RuneScape bingo events")}
          </p>
          <h2 class="mt-4 text-3xl font-semibold tracking-tight text-balance">
            {dgettext("landing", "Run your bingo entirely from Discord")}
          </h2>
          <p class="mt-6 text-lg leading-8 text-base-content/70 text-balance">
            {dgettext(
              "landing",
              "YABET keeps the whole event where your clan already lives. Players sign up and submit their drops with a Discord command. Progress on skilling and boss tiles is pulled from Wise Old Man on its own. No spreadsheets, no forms, no accounts for players to create."
            )}
          </p>
          <div class="mt-10 flex flex-col items-center justify-center gap-3 sm:flex-row">
            <.link navigate={~p"/log-in"} class="btn btn-primary">
              {dgettext("landing", "Admin sign in")}
            </.link>
            <a
              href="https://github.com/hyftar/yet-another-bingo-event-tool"
              class="btn btn-ghost"
            >
              {dgettext("landing", "Read the source")}
            </a>
          </div>
          <p class="mt-4 text-sm text-base-content/60">
            {dgettext("landing", "Only event organisers need an account.")}
          </p>
        </div>
      </section>

      <%!-- How it works --%>
      <section class="border-t border-base-200 bg-base-200/40 px-4 py-16 sm:px-6 lg:px-8">
        <div class="mx-auto max-w-5xl">
          <h2 class="text-2xl font-semibold tracking-tight">
            {dgettext("landing", "How it works")}
          </h2>
          <p class="mt-2 max-w-2xl text-base-content/70">
            {dgettext(
              "landing",
              "Four steps, and three of them happen without anyone leaving Discord."
            )}
          </p>

          <ol class="mt-10 grid gap-6 sm:grid-cols-2 lg:grid-cols-4">
            <li class="card bg-base-100 border border-base-300">
              <div class="card-body gap-3">
                <div class="flex items-center gap-3">
                  <span class="badge badge-primary badge-lg font-semibold">1</span>
                  <.icon name="hero-squares-2x2" class="size-5 text-base-content/50" />
                </div>
                <h3 class="card-title text-base">
                  {dgettext("landing", "An admin builds the board")}
                </h3>
                <p class="text-sm text-base-content/70">
                  {dgettext(
                    "landing",
                    "Create the event here, lay out the tiles, set the points and the dates, and connect the Discord server it runs in."
                  )}
                </p>
              </div>
            </li>

            <li class="card bg-base-100 border border-base-300">
              <div class="card-body gap-3">
                <div class="flex items-center gap-3">
                  <span class="badge badge-primary badge-lg font-semibold">2</span>
                  <.icon name="hero-user-plus" class="size-5 text-base-content/50" />
                </div>
                <h3 class="card-title text-base">
                  {dgettext("landing", "Players register in Discord")}
                </h3>
                <p class="text-sm text-base-content/70">
                  {dgettext(
                    "landing",
                    "One slash command with their RuneScape name puts a player on a team and enters them into the Wise Old Man competition for the event."
                  )}
                </p>
              </div>
            </li>

            <li class="card bg-base-100 border border-base-300">
              <div class="card-body gap-3">
                <div class="flex items-center gap-3">
                  <span class="badge badge-primary badge-lg font-semibold">3</span>
                  <.icon name="hero-camera" class="size-5 text-base-content/50" />
                </div>
                <h3 class="card-title text-base">
                  {dgettext("landing", "Drops are submitted in Discord")}
                </h3>
                <p class="text-sm text-base-content/70">
                  {dgettext(
                    "landing",
                    "A player posts the screenshot with a command, picks the tile it claims, and the submission lands in the review queue with the message it came from."
                  )}
                </p>
              </div>
            </li>

            <li class="card bg-base-100 border border-base-300">
              <div class="card-body gap-3">
                <div class="flex items-center gap-3">
                  <span class="badge badge-primary badge-lg font-semibold">4</span>
                  <.icon name="hero-check-circle" class="size-5 text-base-content/50" />
                </div>
                <h3 class="card-title text-base">
                  {dgettext("landing", "Admins approve, boards update")}
                </h3>
                <p class="text-sm text-base-content/70">
                  {dgettext(
                    "landing",
                    "Approve or reject from one queue. Tiles are complete, points are awarded, and a daily summary is posted back to the Discord channel."
                  )}
                </p>
              </div>
            </li>
          </ol>
        </div>
      </section>

      <%!-- What you don't have to do --%>
      <section class="px-4 py-16 sm:px-6 lg:px-8">
        <div class="mx-auto grid max-w-5xl gap-10 lg:grid-cols-2">
          <div>
            <h2 class="text-2xl font-semibold tracking-tight">
              {dgettext("landing", "Only admins register")}
            </h2>
            <p class="mt-3 text-base-content/70">
              {dgettext(
                "landing",
                "Every player-facing interaction is a Discord command, so a player's Discord account is their identity. There is no sign-up required, no password to forget, and no link to chase down."
              )}
            </p>
            <ul class="mt-6 space-y-3 text-sm">
              <li class="flex gap-3">
                <.icon name="hero-check" class="size-5 shrink-0 text-success" />
                <span>
                  {dgettext("landing", "Registration and team assignment through a slash command.")}
                </span>
              </li>
              <li class="flex gap-3">
                <.icon name="hero-check" class="size-5 shrink-0 text-success" />
                <span>
                  {dgettext(
                    "landing",
                    "Drop submissions as screenshots, attached to the tile they claim."
                  )}
                </span>
              </li>
              <li class="flex gap-3">
                <.icon name="hero-check" class="size-5 shrink-0 text-success" />
                <span>
                  {dgettext("landing", "Standings and daily summaries posted back into the channel.")}
                </span>
              </li>
            </ul>
          </div>

          <div>
            <h2 class="text-2xl font-semibold tracking-tight">
              {dgettext("landing", "Tracked automatically")}
            </h2>
            <p class="mt-3 text-base-content/70">
              {dgettext(
                "landing",
                "Tiles that are really just numbers going up do not need a screenshot at all. YABET creates a Wise Old Man competition for the event and polls it, so XP and kill counts tiles take care of themselves."
              )}
            </p>
            <ul class="mt-6 space-y-3 text-sm">
              <li class="flex gap-3">
                <.icon name="hero-arrow-path" class="size-5 shrink-0 text-info" />
                <span>
                  {dgettext("landing", "Participants synced to the Wise Old Man competition.")}
                </span>
              </li>
              <li class="flex gap-3">
                <.icon name="hero-chart-bar" class="size-5 shrink-0 text-info" />
                <span>
                  {dgettext(
                    "landing",
                    "Metric gains polled through the event and rolled up per team."
                  )}
                </span>
              </li>
              <li class="flex gap-3">
                <.icon name="hero-clock" class="size-5 shrink-0 text-info" />
                <span>
                  {dgettext("landing", "A summary of the day's progress delivered every night.")}
                </span>
              </li>
            </ul>
          </div>
        </div>
      </section>
    </Layouts.Landing.shell>
    """
  end
end
