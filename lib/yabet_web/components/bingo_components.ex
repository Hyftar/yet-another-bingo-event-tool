defmodule YabetWeb.BingoComponents do
  @moduledoc """
  Components shared by the admin pages: event cards, status badges, formatting.

  Copy here goes through the `bingo` gettext domain, because it is the shared
  vocabulary of the app (statuses, teams, tiles) rather than the wording of any
  one page.

  TODO: the functions here take plain maps because there is no `Yabet.Bingo.Event`
  struct yet. Once resources exist, tighten the `attr` types and drop the
  defensive `Map.get/3` calls.
  """
  use Phoenix.Component
  use Gettext, backend: YabetWeb.Gettext

  import YabetWeb.CoreComponents, only: [icon: 1]

  @doc """
  A badge naming an event's lifecycle state.

  TODO: keep the clauses of `status_label/1` in sync with the `:status` attribute
  on the future `Yabet.Bingo.Event` resource. An Ash enum type would let this read
  the values instead of hard-coding them.
  """
  attr :status, :atom, required: true

  def status_badge(assigns) do
    assigns =
      assign(
        assigns,
        label: status_label(assigns.status),
        badge_class: status_class(assigns.status)
      )

    ~H"""
    <span class={["badge badge-sm", @badge_class]}>{@label}</span>
    """
  end

  # Translated at call time rather than held in a module attribute, so switching
  # locale mid-session picks up the new wording.
  defp status_label(:draft), do: dgettext("bingo", "Draft")
  defp status_label(:open), do: dgettext("bingo", "Open for registration")
  defp status_label(:running), do: dgettext("bingo", "Running")
  defp status_label(:finished), do: dgettext("bingo", "Finished")
  defp status_label(_other), do: dgettext("bingo", "Unknown")

  defp status_class(:draft), do: "badge-ghost"
  defp status_class(:open), do: "badge-info"
  defp status_class(:running), do: "badge-success"
  defp status_class(:finished), do: "badge-neutral"
  defp status_class(_other), do: "badge-ghost"

  @doc """
  A count with a label, for the summary row at the top of a page.

  The caller translates `label` and `hint`; they belong to whichever page is
  showing them.
  """
  attr :label, :string, required: true
  attr :value, :any, required: true
  attr :hint, :string, default: nil
  attr :emphasis, :boolean, default: false, doc: "draw attention to a non-zero value"

  def summary_tile(assigns) do
    ~H"""
    <div class={[
      "card border bg-base-100",
      if(@emphasis, do: "border-warning", else: "border-base-300")
    ]}>
      <div class="card-body gap-1 p-5">
        <span class="text-xs font-medium uppercase tracking-wide text-base-content/60">
          {@label}
        </span>
        <span class={["text-3xl font-semibold tabular-nums", @emphasis && "text-warning"]}>
          {@value}
        </span>
        <span :if={@hint} class="text-xs text-base-content/60">{@hint}</span>
      </div>
    </div>
    """
  end

  @doc """
  One event, as shown on the dashboard.

  Events with submissions waiting are outlined and carry a count, so a glance at
  the dashboard is enough to know where the work is.

  `team_count` and `participant_count` are aggregates and have to be loaded.
  Tiles and submissions have no resource yet, so those counts are read
  defensively and the parts of the card that show them are left out entirely
  rather than rendered as a permanent zero -- an empty progress bar on every card
  would read as "no progress", which is a different claim from "no board".
  """
  attr :event, :map, required: true
  attr :navigate, :any, required: true, doc: "where clicking through leads"

  def event_card(assigns) do
    assigns =
      assigns
      |> assign(:awaiting, Map.get(assigns.event, :pending_submissions, 0))
      |> assign(:tiles_completed, Map.get(assigns.event, :tiles_completed, 0))
      |> assign(:tiles_total, Map.get(assigns.event, :tiles_total, 0))

    ~H"""
    <.link
      navigate={@navigate}
      class={[
        "card border bg-base-100 transition hover:bg-base-200",
        if(@awaiting > 0, do: "border-warning border-2", else: "border-base-300")
      ]}
    >
      <div class="card-body gap-4">
        <div class="flex items-start justify-between gap-4">
          <div class="space-y-1">
            <h3 class="card-title text-base">{@event.name}</h3>
            <p class="text-xs text-base-content/60">
              {format_range(@event.starts_at, @event.ends_at)}
            </p>
          </div>
          <.status_badge status={@event.status} />
        </div>

        <div :if={@awaiting > 0} class="flex items-center gap-2 text-sm font-medium text-warning">
          <.icon name="hero-inbox-arrow-down" class="size-4" />
          {dngettext(
            "bingo",
            "1 submission to review",
            "%{count} submissions to review",
            @awaiting
          )}
        </div>

        <div class="flex flex-wrap gap-x-6 gap-y-1 text-xs text-base-content/70">
          <span>{dngettext("bingo", "%{count} team", "%{count} teams", @event.team_count)}</span>
          <span>
            {dngettext("bingo", "%{count} player", "%{count} players", @event.participant_count)}
          </span>
          <span :if={@tiles_total > 0}>{tile_progress(@tiles_completed, @tiles_total)}</span>
        </div>

        <progress
          :if={@tiles_total > 0}
          class="progress progress-primary w-full"
          value={@tiles_completed}
          max={@tiles_total}
        />
      </div>
    </.link>
    """
  end

  @doc """
  A dashed box for a list that has nothing in it.

  `title` and the inner block are translated by the caller.
  """
  attr :title, :string, required: true
  attr :icon, :string, default: "hero-inbox"
  slot :inner_block

  def empty_state(assigns) do
    ~H"""
    <div class="rounded-box border border-dashed border-base-300 px-6 py-12 text-center">
      <.icon name={@icon} class="mx-auto size-8 text-base-content/30" />
      <p class="mt-3 font-medium">{@title}</p>
      <p class="mt-1 text-sm text-base-content/60">{render_slot(@inner_block)}</p>
    </div>
    """
  end

  @doc """
  A card whose contents are not implemented yet, so the page still reads as a page.

  `title` and `note` are translated by the caller.
  """
  attr :title, :string, required: true
  attr :note, :string, required: true

  def not_built_yet(assigns) do
    ~H"""
    <div class="card border border-dashed border-base-300 bg-base-100">
      <div class="card-body gap-2">
        <h3 class="card-title text-base">
          <.icon name="hero-wrench-screwdriver" class="size-4 text-base-content/40" />
          {@title}
        </h3>
        <p class="text-sm text-base-content/60">{@note}</p>
      </div>
    </div>
    """
  end

  @doc "How many tiles of the board are done, as `37/100 tiles`."
  def tile_progress(completed, total) do
    dgettext("bingo", "%{completed}/%{total} tiles", completed: completed, total: total)
  end

  @doc """
  Formats a `DateTime` as `Aug 18, 18:00 UTC`.

  TODO: `Calendar.strftime/2` emits English month names unless it is handed
  `:month_names`. Feed it translated names (or move to a Cldr-backed formatter)
  before shipping a second locale, otherwise dates stay English everywhere.
  """
  def format_datetime(nil), do: "--"

  def format_datetime(%DateTime{} = at) do
    Calendar.strftime(at, dgettext("bingo", "%b %-d, %H:%M UTC"))
  end

  @doc "Formats a start/end pair as a single range."
  def format_range(nil, nil), do: dgettext("bingo", "Dates not set")

  def format_range(%DateTime{} = from, %DateTime{} = to) do
    dgettext("bingo", "%{from} to %{to}",
      from: Calendar.strftime(from, dgettext("bingo", "%b %-d")),
      to: Calendar.strftime(to, dgettext("bingo", "%b %-d, %Y"))
    )
  end
end
