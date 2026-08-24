defmodule Yabet.Bingo do
  @moduledoc """
  Events, boards, tiles, teams and drop submissions.

  This is the core domain: an *event* owns a board, a board is made of *tiles*,
  *teams* race to complete them, and completion is evidenced by *submissions*
  that players post in Discord.

  ## Skeleton

  This domain has no resources yet. What goes here:

  TODO: `Yabet.Bingo.Event` -- name, description, starts_at, ends_at, status
    (`:draft | :open | :running | :finished`), the Discord guild it belongs to,
    and the WOM competition/group it is tracked against. `Yabet.WOM` already
    knows how to talk to Wise Old Man; the event resource is what gives those
    calls something to hang off.
  TODO: `Yabet.Bingo.Board` and `Yabet.Bingo.Tile` -- the grid itself. A tile
    needs a requirement (drop name, metric threshold, or free-form), points, and
    a position on the board.
  TODO: `Yabet.Bingo.Submission` -- a screenshot URL plus the Discord message,
    channel and author it came from, the tile it claims, and a review state
    (`:pending | :approved | :rejected`) with the reviewing admin and a note.
    This is what the review page in `YabetWeb.SubmissionReviewLive` lists.
  TODO: migrate the existing Ecto schemas in `lib/yabet/schemas/` (`Team`,
    `Player`, `Metric`) into Ash resources in this domain, or relate to them.
    Doing it in one move avoids two sources of truth for what a team is.
  TODO: add Ash policies. Read access is effectively public (the Discord bot
    reads boards), writes are admin-only, and submission review is admin-only.
  TODO: expose the actions the Discord bot needs (create submission, fetch board
    state) as a code interface on this domain so the bot never builds changesets
    by hand.
  """

  use Ash.Domain

  resources do
  end
end
