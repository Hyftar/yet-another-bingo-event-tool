defmodule Yabet.Workers.AnnounceRegistrationWorkerTest do
  use Yabet.DataCase, async: true
  use Oban.Testing, repo: Yabet.Repo

  alias Yabet.Bingo
  alias Yabet.Discord.Api.Stub
  alias Yabet.Workers.AnnounceRegistrationWorker

  import Yabet.DiscordFixtures
  import Yabet.Fixtures

  setup do
    Stub.setup()
    :ok
  end

  describe "opening registration" do
    test "enqueues the announcement" do
      event = event(%{status: :draft, discord_channel_id: channel_id()})

      assert {:ok, opened} = Bingo.open_registration(event)
      assert opened.status == :open
      assert_enqueued(worker: AnnounceRegistrationWorker, args: %{event_id: event.id})
    end
  end

  describe "perform/1" do
    test "posts the announcement to the event's channel" do
      event =
        event(%{
          name: "End of summer bingo",
          status: :open,
          discord_channel_id: channel_id(),
          prize_pool: 50_000_000
        })

      assert :ok = perform_job(AnnounceRegistrationWorker, %{event_id: event.id})

      assert_received {:discord, :create_message, [posted_channel, payload]}
      assert posted_channel == String.to_integer(channel_id())
      assert payload.content =~ "End of summer bingo"
    end

    test "cancels rather than retrying an event with no channel" do
      event = event(%{status: :open, discord_channel_id: nil})

      assert {:cancel, {:missing_channel, _}} =
               perform_job(AnnounceRegistrationWorker, %{event_id: event.id})

      refute_received {:discord, :create_message, _}
    end

    test "cancels for an event that no longer exists" do
      assert {:cancel, {:event_not_found, _}} =
               perform_job(AnnounceRegistrationWorker, %{event_id: Ash.UUID.generate()})
    end
  end
end
