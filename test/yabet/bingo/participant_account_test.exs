defmodule Yabet.Bingo.ParticipantAccountTest do
  use Yabet.DataCase, async: true

  alias Yabet.Bingo

  import Yabet.Fixtures

  describe "the account cap" do
    test "a single-account event accepts the first account and refuses the second" do
      event = event(%{max_accounts_per_participant: 1})
      participant = participant(event)

      assert {:ok, _} = Bingo.register_account(participant.id, account().id)

      assert {:error, %Ash.Error.Invalid{} = error} =
               Bingo.register_account(participant.id, account().id)

      assert Exception.message(error) =~ "one account per participant"
    end

    test "a two-account event accepts two and refuses the third" do
      event = event(%{max_accounts_per_participant: 2})
      participant = participant(event)

      assert {:ok, _} = Bingo.register_account(participant.id, account().id)
      assert {:ok, _} = Bingo.register_account(participant.id, account().id)

      assert {:error, %Ash.Error.Invalid{} = error} =
               Bingo.register_account(participant.id, account().id)

      assert Exception.message(error) =~ "2 accounts per participant"
    end

    test "a nil cap means unlimited" do
      event = event(%{max_accounts_per_participant: nil})
      participant = participant(event)

      for _ <- 1..5 do
        assert {:ok, _} =
                 Bingo.register_account(participant.id, account().id)
      end

      assert Bingo.get_participant!(participant.id, load: [:account_count]).account_count == 5
    end
  end

  describe "one account per event" do
    test "an account cannot play for two participants in the same event" do
      event = event(%{max_accounts_per_participant: nil})
      shared = account()

      assert {:ok, _} = Bingo.register_account(participant(event).id, shared.id)

      assert {:error, %Ash.Error.Invalid{} = error} =
               Bingo.register_account(participant(event).id, shared.id)

      assert Exception.message(error) =~ "already registered to another participant"
    end

    test "the same account can play in two different events" do
      shared = account()

      assert {:ok, _} = Bingo.register_account(participant(event()).id, shared.id)
      assert {:ok, _} = Bingo.register_account(participant(event()).id, shared.id)
    end

    test "registering the same account twice to one participant is refused" do
      event = event(%{max_accounts_per_participant: nil})
      participant = participant(event)
      shared = account()

      assert {:ok, _} = Bingo.register_account(participant.id, shared.id)
      assert {:error, %Ash.Error.Invalid{}} = Bingo.register_account(participant.id, shared.id)
    end
  end

  test "event_id is derived from the participant, never from the caller" do
    event = event()
    participant = participant(event)

    assert {:ok, registration} = Bingo.register_account(participant.id, account().id)
    assert registration.event_id == event.id
  end

  test "registering against a participant that does not exist fails cleanly" do
    assert {:error, %Ash.Error.Invalid{}} =
             Bingo.register_account(Ash.UUID.generate(), account().id)
  end
end
