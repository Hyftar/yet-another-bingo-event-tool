defmodule YabetWeb.EventLive.TeamSettings do
  @moduledoc """
  The settings of a team and its Discord channel, on the teams tab of
  `YabetWeb.EventLive.Show`.

  Hooks into that LiveView like `YabetWeb.EventLive.Teams`, which it is part of.
  """

  use Gettext, backend: YabetWeb.Gettext

  import Phoenix.Component, only: [assign: 3, to_form: 1, update: 3]
  import Phoenix.LiveView, only: [attach_hook: 4, put_flash: 3]

  alias Yabet.Bingo.ConfiguredTeam
  alias Yabet.Bingo.TeamChannel
  alias Yabet.Discord.Failure
  alias YabetWeb.EventLive.Teams

  @form "team_settings"

  @doc "Sets it up. To be called from `YabetWeb.EventLive.Teams.attach/1`."
  def attach(socket) do
    socket
    |> assign(:team_form, nil)
    |> attach_hook(:team_settings, :handle_event, &handle_event/3)
    |> attach_hook(:team_channels, :handle_info, &handle_info/2)
  end

  @doc """
  Follows the teams having been read again. An open form takes over what has been saved
  since, such as the ID of a channel just created, and keeps what else is typed in it.
  """
  def refresh(%{assigns: %{team_form: nil}} = socket), do: socket

  def refresh(%{assigns: %{team_form: form}} = socket) do
    team = Teams.find_team(socket, to_string(form.data.id))
    change = team && ConfiguredTeam.new(form.data, team)

    cond do
      is_nil(team) -> assign(socket, :team_form, nil)
      is_nil(change) -> socket
      true -> assign(socket, :team_form, team |> form(socket) |> retype(form, change))
    end
  end

  # The params hold every field, so only the ones that were edited are carried over.
  defp retype(fresh, form, change) do
    saved = Map.keys(change.before)
    # Neither means much without the other.
    saved = if :board_updates_cron in saved, do: [:board_updates_timezone | saved], else: saved
    edited = Map.keys(form.source.source.attributes) -- saved
    typed = Map.take(AshPhoenix.Form.params(form.source), Enum.map(edited, &to_string/1))

    if typed == %{}, do: fresh, else: validate(fresh, typed)
  end

  defp handle_event("configure-team", %{"team" => id}, socket) do
    team = Teams.find_team(socket, id)
    halt(assign(socket, :team_form, team && form(team, socket)))
  end

  defp handle_event("close-team-settings", _params, socket) do
    halt(assign(socket, :team_form, nil))
  end

  defp handle_event("validate-team", %{@form => params}, %{assigns: %{team_form: %{}}} = socket) do
    socket |> update(:team_form, &validate(&1, clean(params))) |> halt()
  end

  defp handle_event("save-team", %{@form => params}, %{assigns: %{team_form: %{}}} = socket) do
    form = socket.assigns.team_form

    case AshPhoenix.Form.submit(form, params: clean(params)) do
      {:ok, team} ->
        socket
        |> remember(ConfiguredTeam.new(form.data, team))
        |> assign(:team_form, nil)
        |> Teams.load()
        |> halt()

      {:error, form} ->
        halt(assign(socket, :team_form, form))
    end
  end

  # Saved or cancelled in the meantime.
  defp handle_event(event, _params, socket) when event in ["validate-team", "save-team"] do
    halt(socket)
  end

  defp handle_event("create-channels", params, socket) do
    teams =
      case params do
        %{"team" => id} -> List.wrap(Teams.find_team(socket, id))
        _every_team -> Enum.map(socket.assigns.roster.teams, & &1.team)
      end

    case TeamChannel.enqueue(teams) do
      0 ->
        socket |> Teams.load() |> halt()

      count ->
        socket
        |> put_flash(
          :info,
          dngettext(
            "teams",
            "Creating a channel for %{count} team. Its ID is filled in once it is there.",
            "Creating channels for %{count} teams. Their IDs are filled in as they are made.",
            count
          )
        )
        |> halt()
    end
  end

  defp handle_event("set-up-channel", %{"team" => id}, socket) do
    with %{} = team <- Teams.find_team(socket, id),
         true <- TeamChannel.managed?(team) do
      TeamChannel.set_up(team, opts(socket))

      put_flash(
        socket,
        :info,
        dgettext("teams", "Adding the players of %{team} to its channel.", team: team.team_name)
      )
    else
      _gone_or_changed -> Teams.load(socket)
    end
    |> halt()
  end

  defp handle_event("delete-channel", %{"team" => id}, socket) do
    with %{} = team <- Teams.find_team(socket, id),
         {:ok, _team} <- TeamChannel.delete(team, opts(socket)) do
      put_flash(
        socket,
        :info,
        dgettext("teams", "Deleted the channel of %{team}.", team: team.team_name)
      )
    else
      nil -> socket
      {:error, reason} -> put_flash(socket, :error, not_deleted(reason))
    end
    |> Teams.load()
    |> halt()
  end

  defp handle_event(_other, _params, socket), do: {:cont, socket}

  defp handle_info({:team_channel_failed, team_name, reason}, socket) do
    socket |> put_flash(:error, explain(reason, team_name)) |> halt()
  end

  defp handle_info(_other, socket), do: {:cont, socket}

  defp not_deleted(:in_use) do
    dgettext(
      "teams",
      "Something has been posted in this channel, so it was not deleted. It can still be deleted on Discord."
    )
  end

  defp not_deleted(reason) do
    case Failure.kind(reason) do
      :discord_disabled -> dgettext("teams", "The Discord bot is not connected.")
      :forbidden -> dgettext("teams", "The bot is not allowed to delete that channel.")
      _other -> dgettext("teams", "That channel could not be deleted.")
    end
  end

  defp explain(:discord_disabled, team) do
    dgettext(
      "teams",
      "The Discord bot is not connected, so the channel of %{team} was not set up.",
      team: team
    )
  end

  defp explain(:forbidden, team) do
    dgettext(
      "teams",
      "Discord refused to set up the channel of %{team}. The bot needs these permissions: Manage Channels, Manage Roles, View Channels, Send Messages, Embed Links, Attach Files and Read Message History.",
      team: team
    )
  end

  defp explain(:not_found, team) do
    dgettext(
      "teams",
      "Discord does not know the server, channel or player it needed for %{team}. Is the server ID right, and the bot in that server?",
      team: team
    )
  end

  defp explain(_reason, team) do
    dgettext("teams", "The channel of %{team} could not be set up. Try again later.", team: team)
  end

  defp form(team, socket) do
    team
    |> AshPhoenix.Form.for_update(:configure, [as: @form] ++ opts(socket))
    |> to_form()
  end

  defp validate(form, params), do: AshPhoenix.Form.validate(form, params)

  # The picker always has a timezone in it, which means nothing without an expression.
  defp clean(%{"board_updates_cron" => cron} = params) do
    if String.trim(cron) == "", do: Map.delete(params, "board_updates_timezone"), else: params
  end

  defp clean(params), do: params

  defp remember(socket, nil), do: socket
  defp remember(socket, change), do: update(socket, :teams_undo, &[change | &1])

  defp opts(socket), do: [actor: socket.assigns.current_user]
  defp halt(socket), do: {:halt, socket}
end
