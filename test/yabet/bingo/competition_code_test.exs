defmodule Yabet.Bingo.CompetitionCodeTest do
  use Yabet.DataCase, async: true

  import Yabet.Fixtures

  alias Yabet.Bingo.CompetitionCode
  alias Yabet.Bingo.Event
  alias Yabet.Repo

  @code "123-456-789"

  # Straight from the table, as somebody with a copy of the database would see it.
  defp stored(event) do
    %{rows: [[value]]} =
      Repo.query!("SELECT encrypted_wom_verification_code FROM events WHERE id = $1", [
        Ecto.UUID.dump!(event.id)
      ])

    value
  end

  defp save(event, attrs) do
    event |> Ash.Changeset.for_update(:update_settings, attrs) |> Ash.update!()
  end

  test "is encrypted in the database, and nothing hands it out unasked" do
    event = event(%{wom_verification_code: @code})

    refute stored(event) =~ @code
    refute Base.decode64!(stored(event)) =~ @code
    refute inspect(event) =~ @code
    assert %Ash.NotLoaded{} = Yabet.Bingo.get_event!(event.id).wom_verification_code
    assert CompetitionCode.fetch(event) == {:ok, @code}
  end

  test "an event without one has nothing stored" do
    event = event()

    assert stored(event) == nil
    assert CompetitionCode.fetch(event) == {:error, :no_code}
  end

  test "is kept by other changes, replaced by a new one, and removed on request" do
    event = event(%{wom_verification_code: @code})

    event = save(event, %{name: "Renamed", remove_wom_verification_code: false})
    assert CompetitionCode.fetch(event) == {:ok, @code}

    event = save(event, %{wom_verification_code: "987-654-321"})
    assert CompetitionCode.fetch(event) == {:ok, "987-654-321"}

    event = save(event, %{remove_wom_verification_code: true})
    assert stored(event) == nil

    event = save(event, %{wom_verification_code: @code, remove_wom_verification_code: true})
    assert CompetitionCode.fetch(event) == {:ok, @code}
  end

  test "is removed even by a page opened before it was saved" do
    stale = event()
    save(stale, %{wom_verification_code: @code})
    assert stored(stale)

    save(stale, %{remove_wom_verification_code: true})
    assert stored(stale) == nil
  end

  test "a new event can come with one" do
    now = DateTime.utc_now()

    event =
      Event
      |> Ash.Changeset.for_create(:plan, %{
        name: "Planned",
        starts_at: now,
        ends_at: DateTime.add(now, 1, :day),
        wom_verification_code: @code
      })
      |> Ash.create!()

    assert CompetitionCode.fetch(event) == {:ok, @code}
  end
end
