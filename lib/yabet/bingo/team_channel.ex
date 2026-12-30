defmodule Yabet.Bingo.TeamChannel do
  @moduledoc """
  The private Discord channel of a team.

  An admin can type in the ID of any channel, and that is where the team's board goes. Or
  `create/2` makes one that only the team can see, fills in its ID, lets the players in
  and explains to them how to play. From then on, whoever joins or leaves the team is let
  into it or out of it, also while the team is using another one.

  Only a channel the app created is ever changed or deleted by it. One that was typed in
  belongs to somebody else, who has decided who can see it.
  """

  alias Yabet.Bingo
  alias Yabet.Bingo.Participant
  alias Yabet.Bingo.Team
  alias Yabet.Discord.Api
  alias Yabet.Discord.ChannelAccess
  alias Yabet.Discord.Failure
  alias Yabet.Workers.CreateTeamChannelWorker
  alias Yabet.Workers.PostTeamWelcomeWorker
  alias Yabet.Workers.SyncChannelAccessWorker

  require Ash.Query
  require Logger

  @text_channel 0
  @name_limit 100

  @doc "Queues a channel for each of the teams. Those that have one are left alone."
  @spec enqueue([Team.t()]) :: non_neg_integer()
  def enqueue(teams) do
    missing = Enum.reject(teams, & &1.discord_channel_id)
    Enum.each(missing, &(%{team_id: &1.id} |> CreateTeamChannelWorker.new() |> Oban.insert!()))
    length(missing)
  end

  @doc "Whether the channel the team uses is one the app created."
  @spec managed?(Team.t()) :: boolean()
  def managed?(%{discord_channel_id: id, discord_created_channel_id: created}) do
    id != nil and id == created
  end

  @doc """
  Creates the channel. The team has to have its event loaded.

  Everybody else in the server is kept out, other than those whose role lets them see
  every channel.
  """
  @spec create(Team.t(), keyword()) :: {:ok, Team.t()} | {:error, term()}
  def create(team, opts \\ [])

  def create(%{discord_channel_id: id}, _opts) when not is_nil(id), do: {:error, :has_channel}

  def create(%{event: %{discord_guild_id: guild}}, _opts) when guild in [nil, ""],
    do: {:error, :missing_server}

  def create(%{event: event} = team, opts) do
    guild_id = String.to_integer(event.discord_guild_id)

    case earlier(team, guild_id) do
      {:ok, channel_id} -> reconnect(team, channel_id, opts)
      {:error, :none} -> create_new(team, guild_id, opts)
      {:error, reason} -> {:error, reason}
    end
  end

  # One created before that the team has stopped using. Making another would leave it on
  # Discord with nobody keeping track of who is in it.
  defp earlier(%{discord_created_channel_id: nil}, _guild_id), do: {:error, :none}

  defp earlier(%{discord_created_channel_id: id}, guild_id) do
    case Api.get_channel(String.to_integer(id)) do
      {:ok, %{guild_id: ^guild_id}} -> {:ok, id}
      {:ok, _in_another_server} -> {:error, :none}
      {:error, reason} -> {:error, if(Failure.gone?(reason), do: :none, else: reason)}
    end
  end

  defp create_new(team, guild_id, opts) do
    with {:ok, bot_id} <- Api.bot_user_id(),
         {:ok, channel} <-
           Api.create_channel(guild_id, %{
             name: String.slice(team.team_name, 0, @name_limit),
             type: @text_channel,
             permission_overwrites: ChannelAccess.private(guild_id, bot_id)
           }) do
      connect(team, to_string(channel.id), opts)
    end
  end

  defp reconnect(team, channel_id, opts) do
    save(fn -> Bingo.reconnect_team_channel(team, channel_id, opts) end, opts)
  end

  # Nobody would know of the channel if its ID could not be saved, and trying again would
  # make another.
  defp connect(team, channel_id, opts) do
    with {:error, reason} <-
           save(fn -> Bingo.connect_team_channel(team, channel_id, opts) end, opts) do
      discard(channel_id)
      {:error, reason}
    end
  rescue
    error ->
      Logger.error("could not save channel #{channel_id} of team #{team.id}")
      # The connection can also break after the change went through.
      if not saved?(team, channel_id), do: discard(channel_id)
      reraise error, __STACKTRACE__
  end

  defp save(connect, opts) do
    [Team, Participant]
    |> Ash.transact(fn ->
      with {:ok, team} <- connect.() do
        set_up(team, opts)
        team
      end
    end)
    |> case do
      {:ok, team} -> {:ok, team}
      {:error, reason} -> {:error, {:not_saved, reason}}
    end
  end

  defp saved?(team, channel_id) do
    match?({:ok, %{discord_created_channel_id: ^channel_id}}, Bingo.get_team(team.id))
  rescue
    _still_no_database -> false
  end

  defp discard(channel_id) do
    with {:error, reason} <- Api.delete_channel(String.to_integer(channel_id)) do
      Logger.error("channel #{channel_id} is left over on Discord: #{inspect(reason)}")
    end
  end

  @doc """
  Queues letting everybody on the team into the channel, and the first message there.

  Can be repeated for a channel where that did not work the first time: it changes
  nothing for whoever is in already, and the message is only posted once.
  """
  @spec set_up(Team.t(), keyword()) :: :ok
  def set_up(team, opts \\ []) do
    Participant
    |> Ash.Query.filter(team_id == ^team.id and status == :active)
    |> Ash.read!(opts)
    |> Enum.each(&sync_member([team], &1))

    %{team_id: team.id} |> PostTeamWelcomeWorker.new() |> Oban.insert!()
    :ok
  end

  @doc """
  Queues letting a player into or out of the channels of these teams, whichever they
  should be by the time the job runs.
  """
  @spec sync_member([Team.t()], Participant.t()) :: :ok
  def sync_member(_teams, %{discord_user_id: id}) when id in [nil, ""], do: :ok

  def sync_member(teams, participant) do
    for %{discord_created_channel_id: channel} = team when channel != nil <- teams do
      %{
        team_id: team.id,
        event_id: participant.event_id,
        discord_user_id: participant.discord_user_id
      }
      |> SyncChannelAccessWorker.new()
      |> Oban.insert!()
    end

    :ok
  end

  @doc """
  Reads the teams with these ids, and holds off a channel being created for them until the
  transaction is over. Otherwise neither side would know of the other: the channel would
  be set up without the player, and the player moved without there being a channel.
  """
  @spec lock([integer() | nil]) :: [Team.t()]
  def lock(ids) do
    case ids |> Enum.reject(&is_nil/1) |> Enum.uniq() do
      [] ->
        []

      ids ->
        Team
        |> Ash.Query.filter(id in ^ids)
        |> Ash.Query.sort(id: :asc)
        |> Ash.Query.lock("FOR SHARE")
        |> Ash.read!()
    end
  end

  @doc """
  Deletes the channel from Discord, which is how `create/2` is taken back.

  Refused with `:in_use` once anything has been written in it after the first message,
  as that could not be brought back.
  """
  @spec delete(Team.t(), keyword()) :: {:ok, Team.t()} | {:error, term()}
  def delete(team, opts \\ []) do
    # Read again, or a page left open could delete a channel the team no longer uses.
    with {:ok, team} <- Bingo.get_team(team.id, opts),
         true <- managed?(team) || {:error, :not_ours},
         channel_id = String.to_integer(team.discord_channel_id),
         :ok <- delete_unused(channel_id, team.discord_welcome_message_id) do
      Bingo.disconnect_team_channel(team, opts)
    end
  end

  defp delete_unused(channel_id, welcome_id) do
    with {:ok, %{last_message_id: last}} <- Api.get_channel(channel_id),
         true <- last == nil or to_string(last) == welcome_id or {:error, :in_use} do
      Api.delete_channel(channel_id)
    end
    |> case do
      :ok -> :ok
      {:error, reason} -> if Failure.gone?(reason), do: :ok, else: {:error, reason}
    end
  end
end
