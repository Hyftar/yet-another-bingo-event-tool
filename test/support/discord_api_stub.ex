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

  @impl Yabet.Discord.Api
  def create_message(channel_id, payload) do
    record(:create_message, [channel_id, payload])
    {:ok, %{id: 1, channel_id: channel_id}}
  end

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

  defp record(call, args) do
    case Process.get(@owner) do
      nil -> :ok
      owner -> send(owner, {:discord, call, args})
    end
  end
end
