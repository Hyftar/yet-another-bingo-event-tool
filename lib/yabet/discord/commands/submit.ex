defmodule Yabet.Discord.Commands.Submit do
  @moduledoc """
  `/submit <screenshot> [note] [member]`.

  Files a drop for an admin to look at. The player does not say which tile it is
  for: they routinely get that wrong, and the admin has to look at the
  screenshot anyway. What the bot does settle is whose it is, and through that,
  which team's.

  A player who is registered but not on a team yet is not turned away. The drop
  is real either way, and the review page asks for the team instead.
  """

  use Gettext, backend: YabetWeb.Gettext

  alias Yabet.Bingo
  alias Yabet.Discord.Commands.Context
  alias Yabet.Discord.EventLookup
  alias Yabet.Discord.Invocation
  alias Yabet.Discord.Screenshot

  import Yabet.Utils.Wrap

  require Logger

  @screenshot_option "screenshot"
  @note_option "note"
  @note_limit 500

  @doc "The longest note accepted, which Discord enforces in the client."
  @spec note_limit() :: pos_integer()
  def note_limit, do: @note_limit

  @spec run(Invocation.t(), keyword()) :: {:ok, String.t()} | {:error, String.t()}
  def run(%Invocation{} = invocation, opts \\ []) do
    lookup = [lookup: &EventLookup.in_play_for_guild/2]

    with {:ok, context} <- Context.build(invocation, lookup ++ opts),
         {:ok, participant} <- participant(context, opts),
         {:ok, attachment} <- attachment(invocation),
         {:ok, image} <- fetch(attachment),
         :ok <- submit(invocation, context, participant, image, opts) do
      confirmation(context, participant) |> wrap(:ok)
    else
      {:error, message} when is_binary(message) -> {:error, message}
      {:error, reason} -> explain(reason) |> wrap(:error)
    end
  end

  defp participant(context, opts) do
    case Bingo.find_participant!(context.event.id, context.target_id, [load: [:team]] ++ opts) do
      %{status: :active} = participant ->
        {:ok, participant}

      _missing_or_withdrawn ->
        dgettext("discord", "%{member} is not registered for **%{event}**.",
          member: Context.target_mention(context),
          event: context.event.name
        )
        |> wrap(:error)
    end
  end

  defp attachment(invocation) do
    case Invocation.attachment_option(invocation, @screenshot_option) do
      nil -> {:error, :not_an_image}
      attachment -> {:ok, attachment}
    end
  end

  defp fetch(attachment) do
    case Screenshot.fetch(attachment) do
      {:error, {:unavailable, reason}} ->
        Logger.warning("could not download a submitted screenshot: #{inspect(reason)}")
        {:error, :unavailable}

      result ->
        result
    end
  end

  defp submit(invocation, context, participant, image, opts) do
    attrs = %{
      event_id: context.event.id,
      participant_id: participant.id,
      team_id: participant.team_id,
      note: note(invocation),
      sent_by_name: if(context.on_behalf?, do: invocation.caller_name),
      image: image
    }

    case Bingo.submit(attrs, opts) do
      {:ok, _submission} ->
        :ok

      {:error, reason} ->
        Logger.error("could not save a submission: #{Exception.message(reason)}")
        {:error, :not_saved}
    end
  end

  defp note(invocation) do
    case Invocation.option(invocation, @note_option) do
      note when is_binary(note) -> String.slice(note, 0, @note_limit)
      _missing -> nil
    end
  end

  defp confirmation(context, %{team: nil}) do
    dgettext("discord", "Drop received for %{member}. An organiser will review it.",
      member: Context.target_mention(context)
    )
  end

  defp confirmation(context, %{team: team}) do
    dgettext("discord", "Drop received for %{member} (**%{team}**). An organiser will review it.",
      member: Context.target_mention(context),
      team: team.team_name
    )
  end

  defp explain(:too_large) do
    dgettext("discord", "That screenshot is too large. The limit is %{limit} MB.",
      limit: Screenshot.max_megabytes()
    )
  end

  defp explain(:not_an_image) do
    dgettext("discord", "Attach the screenshot as a PNG, JPEG, WebP or GIF image.")
  end

  defp explain(:unavailable) do
    dgettext("discord", "I could not download that screenshot from Discord. Try again.")
  end

  defp explain(:not_saved) do
    dgettext("discord", "Something went wrong saving that drop. Try again, or ask an organiser.")
  end
end
