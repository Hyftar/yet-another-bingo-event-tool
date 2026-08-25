defmodule Yabet.Discord.AnnouncementTest do
  use Yabet.DataCase, async: true

  alias Yabet.Discord.Announcement

  import Yabet.Fixtures

  defp fields(payload) do
    payload.embeds
    |> hd()
    |> Map.fetch!(:fields)
    |> Map.new(fn %{name: name, value: value} -> {name, value} end)
  end

  describe "registration_open/1" do
    test "carries the title, the three dates and the prize pool" do
      event =
        event(%{
          name: "End of summer bingo",
          status: :open,
          starts_at: ~U[2026-08-16 00:30:00.000000Z],
          ends_at: ~U[2026-09-28 02:00:00.000000Z],
          registration_closes_at: ~U[2026-08-15 00:00:00.000000Z],
          prize_pool: 50_000_000
        })

      payload = Announcement.registration_open(event)

      assert payload.content =~ "End of summer bingo"
      assert hd(payload.embeds).title == "End of summer bingo"

      assert %{
               "Registration closes" => closes,
               "Starts" => starts,
               "Ends" => ends,
               "Prize pool" => prize
             } = fields(payload)

      # Discord timestamps, so every reader sees them in their own timezone.
      assert closes == "<t:#{DateTime.to_unix(event.registration_closes_at)}:F>"
      assert starts == "<t:#{DateTime.to_unix(event.starts_at)}:F>"
      assert ends == "<t:#{DateTime.to_unix(event.ends_at)}:F>"
      assert prize == "50M gp"
    end

    test "says so rather than leaving a field out when something is not set yet" do
      event = event(%{status: :open, starts_at: nil, ends_at: nil, prize_pool: nil})

      assert %{
               "Registration closes" => "To be announced",
               "Starts" => "To be announced",
               "Ends" => "To be announced",
               "Prize pool" => "To be announced"
             } = fields(Announcement.registration_open(event))
    end

    test "tells players what to actually type" do
      payload = Announcement.registration_open(event(%{status: :open}))

      assert hd(payload.embeds).description =~ "/register"
    end
  end
end
