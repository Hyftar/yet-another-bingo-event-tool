defmodule Yabet.Bingo.SubmissionTest do
  use Yabet.DataCase, async: true

  alias Yabet.Bingo
  alias Yabet.Bingo.Scoreboard

  import Yabet.Fixtures

  setup do
    event = event()
    team = team(event)
    tile = hd(board(event).tiles)

    %{
      event: event,
      team: team,
      tile: tile,
      goal: item_goal(root(tile)),
      player: participant(event, %{team_id: team.id})
    }
  end

  test "approving needs a team and an item goal, both from the same event", context do
    submission = submission(context.player)
    group = root(context.tile)
    foreign_goal = event() |> board() |> Map.fetch!(:tiles) |> hd() |> root() |> item_goal()
    foreign_team = team(event())

    assert {:error, _no_goal} = Bingo.approve_submission(submission, %{})
    assert {:error, _a_group} = Bingo.approve_submission(submission, %{requirement_id: group.id})

    assert {:error, _other_event} =
             Bingo.approve_submission(submission, %{requirement_id: foreign_goal.id})

    assert {:error, _other_event} =
             Bingo.approve_submission(submission, %{
               requirement_id: context.goal.id,
               team_id: foreign_team.id
             })

    teamless = submission(participant(context.event))
    goal = %{requirement_id: context.goal.id}
    assert {:error, _no_team} = Bingo.approve_submission(teamless, goal)
    assert {:ok, _} = Bingo.approve_submission(teamless, Map.put(goal, :team_id, context.team.id))
  end

  test "a goal with approvals cannot be removed, nor can a group around it", context do
    group = Bingo.add_group!(%{parent_id: root(context.tile).id})
    :ok = Bingo.move_requirement(context.goal.id, group.id, 0)

    approved =
      Bingo.approve_submission!(submission(context.player), %{requirement_id: context.goal.id})

    assert {:error, _refused} = Bingo.remove_requirement(context.goal)
    assert {:error, _refused} = Bingo.remove_requirement(group)

    Bingo.unapprove_submission!(approved)
    assert :ok = Bingo.remove_requirement(group)
    assert Bingo.get_submission!(approved.id).requirement_id == nil
  end

  test "only an approved submission can be un-approved", context do
    assert {:error, _pending} = Bingo.unapprove_submission(submission(context.player))
  end

  test "possible duplicates are reposts, and approvals for the same goal and team", context do
    image = %{data: png("same"), content_type: "image/png"}
    submission = submission(context.player, %{image: image})
    repost = submission(participant(context.event), %{image: image})
    same_goal = submission(context.player)
    _unrelated = submission(context.player)

    Bingo.approve_submission!(same_goal, %{requirement_id: context.goal.id})

    ids = fn goal_id ->
      submission
      |> Bingo.possible_duplicates(context.team.id, goal_id)
      |> Enum.map(& &1.id)
      |> Enum.sort()
    end

    assert ids.(nil) == [repost.id]
    assert ids.(context.goal.id) == Enum.sort([repost.id, same_goal.id])
  end

  test "moving a player leaves what they earned with their old team", context do
    Bingo.approve_submission!(submission(context.player), %{requirement_id: context.goal.id})
    rival = team(context.event, %{team_name: "Rivals"})
    Bingo.assign_team!(context.player, rival.id)

    done = context.event.id |> Scoreboard.build() |> Scoreboard.teams_done(context.tile.id)
    assert Enum.map(done, & &1.id) == [context.team.id]
  end

  test "merging participants brings their submissions along", context do
    source = participant(context.event, %{team_id: context.team.id})
    submission = submission(source)

    assert {:ok, _merged} = Bingo.merge_participants(context.player.id, [source.id])
    assert Bingo.get_submission!(submission.id).participant_id == context.player.id
  end

  test "changes are broadcast", context do
    Bingo.SubmissionNotifier.subscribe()
    submission(context.player)
    assert_receive :submissions_changed
  end
end
