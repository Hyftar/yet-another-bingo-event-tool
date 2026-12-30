defmodule Yabet.Bingo.EventCompetition do
  @moduledoc """
  The Wise Old Man competition of an event.

  An admin can type in the ID of any competition, and that is where metric goals are read
  from. Or `create/2` makes one with the teams of the event in it, under the group in the
  event's settings if there is one. From then on `sync/2` has it follow the event: its
  name and dates, the teams, and who is on them.

  Only a competition the app created is ever changed or deleted by it. One that was typed
  in belongs to somebody else.

  WOM has a code for every competition, but for one that belongs to a group it only takes
  the code of the group. So that is the one saved along with it.
  """

  alias Yabet.Bingo
  alias Yabet.Bingo.CompetitionCode
  alias Yabet.Bingo.CompetitionPlan
  alias Yabet.Bingo.CompetitionProblem
  alias Yabet.Bingo.Event
  alias Yabet.WOM.Competitions
  alias Yabet.WOM.Failure
  alias Yabet.WOM.Groups
  alias Yabet.Workers.CreateCompetitionWorker
  alias Yabet.Workers.SyncAccountWorker

  require Ash.Query
  require Logger

  # More than a group starts in the time between two attempts.
  @recent_competitions 20

  @doc "Whether the competition the event uses is one the app created."
  @spec managed?(Event.t()) :: boolean()
  def managed?(%{wom_competition_id: id, wom_created_competition_id: created}) do
    id != nil and id == created
  end

  @doc "Queues its creation, unless something is missing that WOM need not be asked about."
  @spec enqueue(Event.t(), keyword()) :: :ok | {:error, term()}
  def enqueue(event, opts \\ []) do
    with {:ok, event} <- read(event, opts),
         {:ok, _group, _fields} <- prepare(event, opts) do
      %{event_id: event.id} |> CreateCompetitionWorker.new() |> Oban.insert!()
      :ok
    end
  end

  @doc """
  Creates the competition, or goes back to one created before that the event has stopped
  using: making another would leave that one on WOM with nobody keeping it up to date.

  An earlier attempt may have got through without us hearing back. One under a group is
  looked for first, always. Any other could not be changed anyway, as only the answer that
  got lost had its code. So that ends in `:maybe_created`, and with `retry?: true` it does
  also if the attempt before was cut off, by a crash for instance.
  """
  @spec create(Event.t(), keyword()) :: {:ok, Event.t()} | {:error, term()}
  def create(event, opts \\ []) do
    {retry?, opts} = Keyword.pop(opts, :retry?, false)

    with {:ok, event} <- read(event, opts),
         {:ok, group, fields} <- prepare(event, opts) do
      case earlier(event) do
        {:ok, _id} -> reconnect(event, group, opts)
        {:error, :none} -> find_or_create(event, group, fields, retry?, opts)
        {:error, reason} -> {:error, reason}
      end
    end
  end

  defp read(event, opts) do
    with {:ok, nil} <-
           Bingo.get_event(event.id, [load: [:phase], not_found_error?: false] ++ opts) do
      {:error, :event_not_found}
    end
  end

  defp prepare(%{wom_competition_id: id}, _opts) when id != nil, do: {:error, :has_competition}
  defp prepare(%{phase: :finished}, _opts), do: {:error, :over}

  defp prepare(%{starts_at: starts_at, ends_at: ends_at}, _opts)
       when is_nil(starts_at) or is_nil(ends_at),
       do: {:error, :missing_dates}

  defp prepare(event, opts) do
    with {:ok, group} <- group(event),
         %{teams: [_ | _]} = plan <- CompetitionPlan.build(event, opts),
         {:ok, fields} <- CompetitionPlan.creation(plan) do
      {:ok, group, fields}
    else
      %CompetitionPlan{teams: []} -> {:error, :no_players}
      {:error, reason} -> {:error, reason}
    end
  end

  # The group as `{id, code}`.
  defp group(%{wom_group_id: nil}), do: {:ok, nil}

  defp group(%{wom_group_id: id} = event) do
    case CompetitionCode.fetch_group(event) do
      {:ok, code} -> {:ok, {id, code}}
      {:error, :no_code} -> {:error, :no_group_code}
      {:error, reason} -> {:error, reason}
    end
  end

  defp earlier(%{wom_created_competition_id: nil}), do: {:error, :none}

  defp earlier(%{wom_created_competition_id: id}) do
    case Competitions.details(id) do
      {:ok, _details} ->
        {:ok, id}

      {:error, reason} ->
        {:error, if(Failure.kind(reason) == :not_found, do: :none, else: reason)}
    end
  end

  # The code in the settings may be of the competition that was used instead for a while.
  defp reconnect(%{wom_created_group_id: id} = event, {id, code}, opts) do
    saved(Bingo.reconnect_competition(event, both(code), opts))
  end

  defp reconnect(event, _another_group, opts) do
    case CompetitionCode.fetch_created(event) do
      {:ok, code} -> saved(Bingo.reconnect_competition(event, both(code), opts))
      {:error, reason} -> {:error, reason}
    end
  end

  defp both(code), do: %{wom_verification_code: code, wom_created_verification_code: code}

  defp find_or_create(event, {group_id, code} = group, fields, _retry?, opts) do
    case Groups.competitions(group_id, limit: @recent_competitions) do
      {:ok, competitions} ->
        case Enum.find(competitions, &(same?(&1, fields) and not taken?(&1))) do
          nil -> create_new(event, group, fields, opts)
          %{"id" => id} -> connect(event, id, group_id, code, opts)
        end

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp find_or_create(%{wom_competition_problem: %{"kind" => "maybe_created"}}, nil, _, true, _) do
    {:error, :maybe_created}
  end

  defp find_or_create(event, nil, fields, _retry?, opts) do
    create_new(event, nil, fields, opts)
  end

  # Not going by its start, which depends on when it was created if the event had started.
  defp same?(competition, fields) do
    competition["type"] == "team" and competition["title"] == fields.title and
      competition["endsAt"] == fields.endsAt
  end

  # Two events can have the same name and end.
  defp taken?(%{"id" => id}) do
    Event
    |> Ash.Query.filter(wom_competition_id == ^id or wom_created_competition_id == ^id)
    |> Ash.exists?()
  end

  # Noted beforehand, as whatever cuts this off would not leave the time to.
  defp create_new(event, nil, fields, opts) do
    maybe_created = CompetitionProblem.new(:maybe_created, :gone)
    event = Bingo.note_competition_problem!(event, maybe_created, opts)

    case Competitions.create(fields) do
      {:ok, %{"competition" => %{"id" => id}, "verificationCode" => code}} ->
        connect_new(event, id, nil, code, opts)

      {:error, reason} ->
        if Failure.kind(reason) == :unavailable do
          {:error, :maybe_created}
        else
          Bingo.note_competition_problem!(event, nil, opts)
          {:error, reason}
        end
    end
  end

  defp create_new(event, {group_id, code}, fields, opts) do
    fields = Map.merge(fields, %{groupId: group_id, groupVerificationCode: code})

    with {:ok, %{"competition" => %{"id" => id}}} <- Competitions.create(fields) do
      connect_new(event, id, group_id, code, opts)
    end
  end

  # Nobody would know of the competition if its ID could not be saved, and trying again
  # would make another.
  defp connect_new(event, id, group_id, code, opts) do
    with {:error, reason} <- connect(event, id, group_id, code, opts) do
      discard(id, code)
      {:error, reason}
    end
  rescue
    error ->
      Logger.error("could not save competition #{id} of event #{event.id}")
      # The connection can also break after the change went through.
      if not saved?(event, id), do: discard(id, code)
      reraise error, __STACKTRACE__
  end

  defp connect(event, id, group_id, code, opts) do
    saved(Bingo.connect_competition(event, id, group_id, both(code), opts))
  end

  # Without the reason, which has the changeset in it, and that has the code. It is that
  # the event was given a competition in the meantime.
  defp saved({:ok, event}), do: {:ok, event}
  defp saved({:error, _reason}), do: {:error, :not_saved}

  defp saved?(event, id) do
    match?({:ok, %{wom_created_competition_id: ^id}}, Bingo.get_event(event.id))
  rescue
    _still_no_database -> false
  end

  defp discard(id, code) do
    with {:error, reason} <- Competitions.delete(id, code) do
      Logger.error("competition #{id} is left over on Wise Old Man: #{inspect(reason)}")
    end
  end

  @doc """
  Brings the competition in line with the event, asking WOM first what it has so that
  only what differs is sent.

  An event that is over is left alone, so that its results stay what they were. Only its
  dates are still sent if they are what ended it: moving the end to a time that has passed
  is not to have WOM count until the old one.

  Ends in `{:unrecognised, names}` when that went well, but WOM has other profiles than we
  do for some players.
  """
  @spec sync(Event.t(), keyword()) :: :ok | {:error, term()}
  def sync(event, opts \\ []) do
    with {:ok, event} <- read(event, opts),
         :ok <- check_managed(event),
         :ok <- check_playing(event),
         {:ok, details} <- Competitions.details(event.wom_competition_id) do
      plan = CompetitionPlan.build(event, opts)
      changes = CompetitionPlan.changes(plan, details)

      if event.phase == :finished do
        with {:ok, _details} <- edit(event, details, Map.take(changes, [:startsAt, :endsAt])),
             do: :ok
      else
        with {:ok, details} <- edit(event, details, changes),
             do: plan |> CompetitionPlan.unrecognised(details) |> check_recognised()
      end
    end
  end

  defp check_managed(event), do: if(managed?(event), do: :ok, else: {:error, :not_ours})

  defp check_playing(%{status: :finished}), do: {:error, :over}
  defp check_playing(%{starts_at: nil}), do: {:error, :missing_dates}
  defp check_playing(%{ends_at: nil}), do: {:error, :missing_dates}
  defp check_playing(_event), do: :ok

  defp edit(_event, details, changes) when changes == %{}, do: {:ok, details}

  defp edit(event, _details, changes) do
    with {:ok, code} <- code(event) do
      Competitions.edit(event.wom_competition_id, changes, code)
    end
  end

  # The one in the settings goes first: it may be there because WOM was asked for another.
  defp code(event) do
    with {:error, _reason} <- CompetitionCode.fetch(event),
         do: CompetitionCode.fetch_created(event)
  end

  defp check_recognised([]), do: :ok

  # Read again by its id, a renamed account has the right name by the next time. Others
  # take an admin.
  defp check_recognised(registrations) do
    for %{account: %{wom_status: status} = account} when status != :archived <- registrations do
      %{osrs_account_id: account.id} |> SyncAccountWorker.new() |> Oban.insert!()
    end

    {:error, {:unrecognised, Enum.map(registrations, &player_name/1)}}
  end

  # An archived profile has a made-up name, so whose it is helps.
  defp player_name(%{account: account, participant: %{discord_username: nil}}),
    do: account.display_name

  defp player_name(%{account: account, participant: participant}),
    do: "#{account.display_name} (#{participant.discord_username})"

  @doc """
  Deletes the competition from WOM, which is how `create/2` is taken back.

  Not once the event is over, as WOM would not have it created again. Until then nothing
  is lost: gains come from the stats of the players, not from the competition.
  """
  @spec delete(Event.t(), keyword()) :: {:ok, Event.t()} | {:error, term()}
  def delete(event, opts \\ []) do
    # Read again, or a page left open could delete a competition no longer in use.
    with {:ok, event} <- read(event, opts),
         :ok <- check_managed(event),
         :ok <- if(event.phase == :finished, do: {:error, :over}, else: :ok),
         {:ok, code} <- code(event),
         :ok <- delete_from_wom(event.wom_competition_id, code) do
      Bingo.disconnect_competition(event, opts)
    end
  end

  defp delete_from_wom(id, code) do
    case Competitions.delete(id, code) do
      {:ok, _message} -> :ok
      {:error, reason} -> if Failure.kind(reason) == :not_found, do: :ok, else: {:error, reason}
    end
  end
end
