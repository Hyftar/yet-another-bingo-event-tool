defmodule Yabet.Bingo.Registration do
  @moduledoc """
  Participant registration for Bingo events.

  This is what the Discord commands `/register` and `/unregister` ultimately do,
  but none of it is about Discord: a participant is identified by a Discord user id
  and that is the whole of the coupling. Keeping it here means the rules can be
  tested without a gateway, and that an admin tool can reuse them later.

  ## Two phases

  Finding the account on WOM is an HTTP call and must not happen inside a
  database transaction, so `register/3` resolves the account first
  (`Yabet.Osrs.register_from_wom/2`) and only then writes. A player who names an
  account WOM has never heard of gets `:not_on_hiscores` and nothing is created.

  What WOM answers with includes the stats it last saw, which are stored there and
  then. They can be old, so a `Yabet.Workers.RefreshAccountWorker` is queued to get
  current ones. The player does not wait for that.

  ## Why errors are classified after the fact

  `Yabet.Bingo.register_account/3` refuses for three different reasons -- the
  account already plays for someone else, this participant already has it, or the
  event's cap is met -- and two of those are database constraints, so the failure
  arrives as a generic `Ash.Error.Invalid`. Rather than matching on error
  messages, which would break the first time one is reworded, a failed
  registration is classified by querying for the condition that must have caused
  it. That also keeps the answer correct when the cause was a race rather than
  the state we checked before trying.
  """

  alias Yabet.Bingo.Event
  alias Yabet.Bingo.Participant
  alias Yabet.Bingo.ParticipantAccount
  alias Yabet.Workers.RefreshAccountWorker

  require Ash.Query
  require Logger

  @type error ::
          :registration_closed
          | :not_on_hiscores
          | {:wom_unavailable, term()}
          | :account_taken
          | :already_registered
          | {:account_cap, pos_integer()}
          | :not_registered
          | {:invalid, term()}

  @typedoc """
  Who is being registered and what for.

  `discord_username` is only ever displayed, so it is optional; the id is the
  identity.
  """
  @type attrs :: %{
          required(:discord_user_id) => String.t(),
          required(:osrs_username) => String.t(),
          optional(:discord_username) => String.t() | nil
        }

  @doc """
  Registers an OSRS account for the Discord user named in `attrs`.

  Creates the participant if this is their first account in the event, and brings
  a withdrawn participant back to `:active` -- someone who unregistered and
  changed their mind should not end up as a second participant.

  ## Options

    * `:force` - skip the registration window. For organisers acting on someone's
      behalf after registration has closed; ordinary players get
      `{:error, :registration_closed}`.

  """
  @spec register(Event.t(), attrs(), keyword()) ::
          {:ok, %{participant: Participant.t(), account: Ash.Resource.record()}}
          | {:error, error()}
  def register(%Event{} = event, attrs, opts \\ []) do
    {force?, opts} = Keyword.pop(opts, :force, false)

    with :ok <- check_window(event, force?, opts),
         {:ok, account} <- resolve_account(attrs.osrs_username, opts) do
      enter(event, account, attrs, opts)
    end
  end

  @doc """
  Removes every account the Discord user registered for the event and withdraws them.

  The participant row survives, marked `:withdrawn`. Deleting it would lose the
  team they were on and, once submissions exist, everything pointing at them;
  freeing their accounts is the part that actually matters, because that is what
  lets somebody else -- or they themselves -- register those accounts again.

  ## Options

    * `:force` - unregister even after registration has closed. Withdrawing
      mid-event is an organiser's call, not a player's.

  """
  @spec unregister(Event.t(), String.t(), keyword()) ::
          {:ok, %{participant: Participant.t(), usernames: [String.t()]}} | {:error, error()}
  def unregister(%Event{} = event, discord_user_id, opts \\ []) do
    {force?, opts} = Keyword.pop(opts, :force, false)

    with :ok <- check_window(event, force?, opts),
         {:ok, participant} <- fetch_registered(event, discord_user_id, opts) do
      withdraw(participant, opts)
    end
  end

  defp check_window(_event, true, _opts), do: :ok

  defp check_window(event, false, opts) do
    if Ash.load!(event, :registration_open?, opts).registration_open? do
      :ok
    else
      {:error, :registration_closed}
    end
  end

  defp resolve_account(osrs_username, opts) do
    case Yabet.Osrs.register_from_wom(osrs_username, opts) do
      {:ok, account} ->
        {:ok, account}

      {:error, :not_on_hiscores} ->
        {:error, :not_on_hiscores}

      # The player is only told to try again, so the log is where the cause shows.
      {:error, reason} ->
        Logger.error("Registration: could not get an account from WOM: #{inspect(reason)}")
        {:error, {:wom_unavailable, reason}}
    end
  end

  defp upsert_participant(event, attrs, opts) do
    case Yabet.Bingo.find_participant(event.id, attrs.discord_user_id, opts) do
      {:ok, nil} -> create_participant(event, attrs, opts)
      {:ok, participant} -> refresh_participant(participant, attrs, opts)
      {:error, reason} -> {:error, reason}
    end
  end

  defp create_participant(event, attrs, opts) do
    Participant
    |> Ash.Changeset.for_create(
      :create,
      %{
        event_id: event.id,
        discord_user_id: attrs.discord_user_id,
        discord_username: attrs[:discord_username]
      },
      opts
    )
    |> Ash.create()
  end

  # Registering again is also how a withdrawn participant comes back, and how a
  # display name that changed on Discord catches up.
  defp refresh_participant(participant, attrs, opts) do
    participant
    |> Ash.Changeset.for_update(
      :update,
      %{status: :active, discord_username: attrs[:discord_username]},
      opts
    )
    |> Ash.update()
  end

  # Together or not at all: a player whose account is refused should not be left
  # behind as a participant with nothing to play on.
  defp enter(event, account, attrs, opts) do
    [Participant, ParticipantAccount]
    |> Ash.transact(fn ->
      with {:ok, participant} <- upsert_participant(event, attrs, opts),
           {:ok, _registration} <-
             Yabet.Bingo.register_account(participant.id, account.id, opts) do
        participant
      end
    end)
    |> case do
      {:ok, participant} ->
        RefreshAccountWorker.enqueue(account)
        {:ok, %{participant: participant, account: account}}

      {:error, reason} ->
        {:error, classify(event, account, attrs, reason, opts)}
    end
  end

  defp classify(event, account, attrs, reason, opts) do
    participant = Yabet.Bingo.find_participant!(event.id, attrs.discord_user_id, opts)

    case existing_holder(event, account, opts) do
      nil -> cap_or_invalid(event, participant, reason, opts)
      holder_id when participant != nil and holder_id == participant.id -> :already_registered
      _other -> :account_taken
    end
  end

  defp cap_or_invalid(_event, nil, reason, _opts), do: {:invalid, reason}

  defp cap_or_invalid(event, participant, reason, opts) do
    cap = event.max_accounts_per_participant

    if is_integer(cap) and count_registrations(participant.id, opts) >= cap do
      {:account_cap, cap}
    else
      {:invalid, reason}
    end
  end

  defp existing_holder(event, account, opts) do
    ParticipantAccount
    |> Ash.Query.filter(event_id == ^event.id and osrs_account_id == ^account.id)
    |> Ash.read_one!(opts)
    |> case do
      nil -> nil
      registration -> registration.participant_id
    end
  end

  defp count_registrations(participant_id, opts) do
    ParticipantAccount
    |> Ash.Query.filter(participant_id == ^participant_id)
    |> Ash.count!(opts)
  end

  defp fetch_registered(event, discord_user_id, opts) do
    case Yabet.Bingo.find_participant(event.id, discord_user_id, opts) do
      {:ok, nil} -> {:error, :not_registered}
      {:ok, participant} -> {:ok, Ash.load!(participant, [:accounts], opts)}
      {:error, reason} -> {:error, {:invalid, reason}}
    end
  end

  defp withdraw(participant, opts) do
    usernames = Enum.map(participant.accounts, & &1.display_name)

    if usernames == [] and participant.status == :withdrawn do
      {:error, :not_registered}
    else
      Participant
      |> Ash.transact(fn -> do_withdraw(participant, opts) end, opts)
      |> case do
        {:ok, participant} -> {:ok, %{participant: participant, usernames: usernames}}
        {:error, reason} -> {:error, {:invalid, reason}}
      end
    end
  end

  defp do_withdraw(participant, opts) do
    ParticipantAccount
    |> Ash.Query.filter(participant_id == ^participant.id)
    |> Ash.read!(opts)
    |> Enum.each(&Ash.destroy!(&1, opts))

    participant
    |> Ash.Changeset.for_update(:withdraw, %{}, opts)
    |> Ash.update!()
  end
end
