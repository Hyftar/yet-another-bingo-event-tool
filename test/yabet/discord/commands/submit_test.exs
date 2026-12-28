defmodule Yabet.Discord.Commands.SubmitTest do
  use Yabet.DataCase, async: true

  alias Yabet.Bingo
  alias Yabet.Discord.Api.Stub
  alias Yabet.Discord.Commands
  alias Yabet.Discord.Screenshot

  import Yabet.DiscordFixtures
  import Yabet.Fixtures

  @attachment_id "120000000000000000"

  setup do
    Stub.setup()
    Req.Test.stub(Screenshot, &Plug.Conn.send_resp(&1, 200, png()))

    event = event(%{discord_guild_id: guild_id()})
    %{event: event, team: team(event)}
  end

  defp submit(options \\ %{}, attrs \\ %{}) do
    %{
      name: "submit",
      options: Map.merge(%{"screenshot" => @attachment_id}, options),
      resolved_attachments: %{
        @attachment_id => %{url: "https://cdn.discordapp.com/a/drop.png", size: 10}
      }
    }
    |> Map.merge(attrs)
    |> invocation()
    |> Commands.handle()
  end

  defp player(context, attrs \\ %{}) do
    participant(
      context.event,
      Map.merge(%{discord_user_id: caller_id(), team_id: context.team.id}, attrs)
    )
  end

  test "files the drop under the player's team", context do
    player = player(context)

    assert {:ok, message} = submit(%{"note" => "Zulrah unique"})
    assert message =~ "Grape Nutz"

    assert [submission] = Bingo.list_submissions!(%{}, load: [:screenshot])
    assert submission.participant_id == player.id
    assert submission.team_id == context.team.id
    assert submission.status == :pending
    assert submission.note == "Zulrah unique"
    assert submission.sent_by_name == nil
    assert %{content_type: "image/png"} = submission.screenshot
  end

  test "accepts one from a player without a team", context do
    player(context, %{team_id: nil})

    assert {:ok, _message} = submit()
    assert [%{team_id: nil}] = Bingo.list_submissions!()
  end

  test "lets an organiser send one in for somebody else", context do
    mate = participant(context.event, %{discord_user_id: "123", team_id: context.team.id})
    on_behalf = [%{"member" => "123"}, %{resolved_users: %{"123" => "Mate"}}]

    assert {:error, refusal} = apply(&submit/2, on_behalf)
    assert refusal =~ "Only organisers"

    Stub.permissions([:manage_guild])
    assert {:ok, _message} = apply(&submit/2, on_behalf)

    assert [submission] = Bingo.list_submissions!()
    assert submission.participant_id == mate.id
    assert submission.sent_by_name == "player"
  end

  test "turns away strangers and players who withdrew", context do
    assert {:error, message} = submit()
    assert message =~ "is not registered"

    player(context, %{status: :withdrawn})
    assert {:error, _message} = submit()
  end

  test "says what is wrong with the file", context do
    player(context)
    Req.Test.stub(Screenshot, &Plug.Conn.send_resp(&1, 200, "not an image"))

    assert {:error, message} = submit()
    assert message =~ "PNG"
    assert Bingo.list_submissions!() == []
  end

  test "goes to the event in play when another is open for registration", context do
    player(context)

    event(%{
      discord_guild_id: guild_id(),
      status: :open,
      starts_at: DateTime.add(DateTime.utc_now(), 7, :day),
      ends_at: DateTime.add(DateTime.utc_now(), 14, :day)
    })

    assert {:ok, _message} = submit()
  end

  test "is refused before the event starts", context do
    player(context)
    starts_at = DateTime.add(DateTime.utc_now(), 1, :day)
    ends_at = DateTime.add(starts_at, 1, :day)
    Bingo.update_event!(context.event, %{status: :open, starts_at: starts_at, ends_at: ends_at})

    assert {:error, message} = submit()
    assert message =~ "No bingo"
  end
end
