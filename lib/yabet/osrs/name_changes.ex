defmodule Yabet.Osrs.NameChanges do
  @moduledoc """
  The renames of an account that Wise Old Man has been told about, and telling it of
  another.

  WOM does not notice a rename by itself: until somebody reports it, the new name is a
  player of its own and the old one stands still. Players with its RuneLite plugin have
  that done for them. WOM accepts most of them within seconds, and leaves the doubtful
  ones to a moderator.

  Read from WOM each time rather than stored, since anybody can report one.
  """

  alias Yabet.Bingo.RosterNotifier
  alias Yabet.Osrs
  alias Yabet.Osrs.Username
  alias Yabet.WOM.Names

  require Logger

  @enforce_keys [:id, :old_name, :new_name, :status, :submitted_at]
  defstruct [:id, :old_name, :new_name, :status, :reason, :submitted_at, :resolved_at]

  @type t :: %__MODULE__{
          id: integer(),
          old_name: String.t(),
          new_name: String.t(),
          status: :pending | :approved | :denied,
          reason: String.t() | nil,
          submitted_at: DateTime.t(),
          resolved_at: DateTime.t() | nil
        }

  # The game's own rules for a name.
  @name ~r/\A[A-Za-z0-9](?:[A-Za-z0-9 _-]{0,10}[A-Za-z0-9])?\z/

  # As many as WOM gives at once.
  @page_size 50

  @doc """
  What has been reported about `account`, newest first.

  Brings the account and its past names up to date along the way, as it is otherwise
  only read again while it plays in an event.
  """
  @spec list(Ash.Resource.record(), keyword()) :: {:ok, [t()]} | {:error, term()}
  def list(account, opts \\ []) do
    with {:ok, account} <- refresh(account, opts),
         {:ok, found} <- search(account.display_name) do
      own = Enum.filter(found, &(&1["playerId"] == account.wom_player_id))
      {:ok, Enum.flat_map(own, &parse/1)}
    end
  end

  @doc """
  Reports to WOM that `account` is now called `new_name`. This cannot be taken back,
  other than by WOM turning it down.

  WOM only goes by the old name, whoever has it by now. So the account is looked up by
  its id first, and nothing is sent if it is no longer the name we know:
  `{:error, :name_moved}`.
  """
  @spec submit(Ash.Resource.record(), String.t(), keyword()) ::
          :ok | {:error, :invalid_name | :same_name | :name_moved | term()}
  def submit(account, new_name, opts \\ []) do
    new_name = String.trim(new_name)

    with :ok <- check_name(new_name),
         {:ok, current} <- refresh(account, opts),
         :ok <- check_same_account(account, current),
         :ok <- check_different(current, new_name),
         {:ok, _change} <- Names.submit(current.display_name, new_name) do
      :ok
    end
  end

  defp check_name(name), do: if(Regex.match?(@name, name), do: :ok, else: {:error, :invalid_name})

  defp check_same_account(known, current) do
    if Username.normalize(known.display_name) == Username.normalize(current.display_name),
      do: :ok,
      else: {:error, :name_moved}
  end

  defp check_different(%{display_name: name}, name), do: {:error, :same_name}
  defp check_different(_account, _name), do: :ok

  # The search is by the start of a name, so it finds other players as well. When they
  # fill the page, the ones still waiting are the ones that must not be missed.
  defp search(name) do
    with {:ok, found} <- changes(name, []) do
      if length(found) < @page_size do
        {:ok, found}
      else
        with {:ok, pending} <- changes(name, status: :pending) do
          {:ok,
           (found ++ pending)
           |> Enum.uniq_by(& &1["id"])
           |> Enum.sort_by(& &1["createdAt"], :desc)}
        end
      end
    end
  end

  defp changes(name, params) do
    case Names.search(name, [limit: @page_size] ++ params) do
      {:ok, found} when is_list(found) -> {:ok, found}
      {:ok, unexpected} -> {:error, {:unexpected_body, unexpected}}
      {:error, reason} -> {:error, reason}
    end
  end

  defp refresh(account, opts) do
    with {:ok, account} <- Osrs.sync_account(account, opts) do
      refresh_names(account, opts)
      RosterNotifier.broadcast_account(account.id)
      {:ok, account}
    end
  end

  # Worth a try, no more: the nightly `Yabet.Workers.SyncNameChangesWorker` does it too.
  defp refresh_names(account, opts) do
    names = Osrs.names_for_account!(account.id, opts)

    unless Enum.any?(names, &(&1.valid_to == nil and &1.display_name == account.display_name)) do
      with {:error, reason} <- Osrs.sync_name_history(account, opts), do: log(account, reason)
    end
  rescue
    error -> log(account, error)
  end

  defp log(account, reason) do
    Logger.warning(
      "NameChanges: could not read the names of #{account.wom_player_id}: #{inspect(reason)}"
    )
  end

  defp parse(%{"status" => status} = change) when status in ~w(pending approved denied) do
    [
      %__MODULE__{
        id: change["id"],
        old_name: change["oldName"],
        new_name: change["newName"],
        status: String.to_existing_atom(status),
        reason: get_in(change, ["reviewContext", "reason"]),
        submitted_at: timestamp(change["createdAt"]),
        resolved_at: timestamp(change["resolvedAt"])
      }
    ]
  end

  defp parse(_unknown_status), do: []

  defp timestamp(value) when is_binary(value) do
    case DateTime.from_iso8601(value) do
      {:ok, at, _offset} -> at
      {:error, _reason} -> nil
    end
  end

  defp timestamp(_missing), do: nil
end
