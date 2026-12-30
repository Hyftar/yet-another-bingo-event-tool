defmodule Yabet.Discord.Api.Stub do
  @moduledoc """
  A `Yabet.Discord.Api` that answers in the test process instead of over the network.

  Every call is recorded by sending a message to the process that set the stub
  up, so a test asserts on what the bot tried to send with `assert_received`
  rather than by reaching into state. Behaviour is per-test, held in the process
  dictionary, so the tests stay async.

      Stub.setup()
      Stub.permissions([:manage_guild])

      assert {:ok, _} = Register.run(invocation)
      assert_received {:discord, :edit_interaction_response, [_source, %{content: content}]}

  Defaults are deliberately unhelpful: no permissions, and every call succeeds.
  `answer/2` replaces what one of the channel calls comes back with.
  A test that cares says so.
  """

  @behaviour Yabet.Discord.Api

  @owner :yabet_discord_stub_owner
  @permissions :yabet_discord_stub_permissions

  @doc "Points the stub at the calling process. Call once per test."
  @spec setup() :: :ok
  def setup do
    Process.put(@owner, self())
    :ok
  end

  @doc "What `member_permissions/1` will answer for the rest of the test."
  @spec permissions([atom()]) :: :ok
  def permissions(permissions) do
    Process.put(@permissions, permissions)
    :ok
  end

  @doc "What `call` will answer for the rest of the test."
  @spec answer(atom(), term()) :: :ok
  def answer(call, result) do
    Process.put({__MODULE__, call}, result)
    :ok
  end

  @impl Yabet.Discord.Api
  def create_message(channel_id, payload) do
    record(:create_message, [channel_id, payload])
    answered(:create_message, {:ok, %{id: 1, channel_id: channel_id}})
  end

  @impl Yabet.Discord.Api
  def create_channel(guild_id, channel) do
    record(:create_channel, [guild_id, channel])
    answered(:create_channel, {:ok, %{id: 710_000_000_000_000_000}})
  end

  @impl Yabet.Discord.Api
  def get_channel(channel_id) do
    record(:get_channel, [channel_id])

    answered(
      :get_channel,
      {:ok, %{id: channel_id, guild_id: 600_000_000_000_000_000, last_message_id: nil}}
    )
  end

  @impl Yabet.Discord.Api
  def delete_channel(channel_id) do
    record(:delete_channel, [channel_id])
    answered(:delete_channel, :ok)
  end

  @impl Yabet.Discord.Api
  def put_channel_permission(channel_id, target_id, permission) do
    record(:put_channel_permission, [channel_id, target_id, permission])
    answered(:put_channel_permission, :ok)
  end

  @impl Yabet.Discord.Api
  def delete_channel_permission(channel_id, target_id) do
    record(:delete_channel_permission, [channel_id, target_id])
    answered(:delete_channel_permission, :ok)
  end

  @impl Yabet.Discord.Api
  def bot_user_id, do: answered(:bot_user_id, {:ok, 720_000_000_000_000_000})

  @impl Yabet.Discord.Api
  def create_interaction_response(source, response) do
    record(:create_interaction_response, [source, response])
    :ok
  end

  @impl Yabet.Discord.Api
  def edit_interaction_response(source, response) do
    record(:edit_interaction_response, [source, response])
    {:ok, %{id: 1}}
  end

  @impl Yabet.Discord.Api
  def bulk_overwrite_guild_commands(guild_id, commands) do
    record(:bulk_overwrite_guild_commands, [guild_id, commands])
    {:ok, commands}
  end

  @impl Yabet.Discord.Api
  def member_permissions(source) do
    record(:member_permissions, [source])
    {:ok, Process.get(@permissions, [])}
  end

  defp answered(call, default), do: lookup({__MODULE__, call}, default)

  defp record(call, args) do
    case lookup(@owner, nil) do
      nil -> :ok
      owner -> send(owner, {:discord, call, args})
    end
  end

  # A LiveView runs in a process of its own, started by the test that set this up.
  defp lookup(key, default) do
    [self() | Process.get(:"$callers", [])]
    |> Enum.find_value(default, fn pid ->
      with {:dictionary, dictionary} <- Process.info(pid, :dictionary) do
        dictionary |> List.keyfind(key, 0, {nil, nil}) |> elem(1)
      end
    end)
  end
end
