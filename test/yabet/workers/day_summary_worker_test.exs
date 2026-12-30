defmodule Yabet.Workers.DaySummaryWorkerTest do
  # The WOM/Discord stubs are global, so these run serially.
  use ExUnit.Case, async: false
  use Oban.Testing, repo: Yabet.Repo

  alias Yabet.Repo
  alias Yabet.Schemas.Metric
  alias Yabet.Schemas.Player
  alias Yabet.Schemas.Team
  alias Yabet.Workers.DaySummaryWorker

  @webhook "https://discord.example/api/webhooks/test"

  setup do
    :ok = Ecto.Adapters.SQL.Sandbox.checkout(Repo)

    # Teams belong to an event now, so one has to exist for them to point at.
    event = Yabet.Bingo.create_event!(%{name: "Test Bingo", status: :running})

    System.put_env("WOM_COMPETITION_ID", "12345")

    on_exit(fn -> System.delete_env("WOM_COMPETITION_ID") end)

    %{event: event}
  end

  # Answers the WOM competition details request, crediting `gained` to each
  # player named in `gains`.
  defp stub_wom(gains) do
    Req.Test.stub(Yabet.WOM.Client, fn conn ->
      metric = Plug.Conn.fetch_query_params(conn).query_params["metrics"]

      participations =
        Enum.map(gains, fn {display_name, gained} ->
          %{
            "player" => %{
              "displayName" => display_name,
              "username" => String.downcase(display_name)
            },
            "deltas" => [%{"metric" => metric, "values" => %{"gained" => gained}}]
          }
        end)

      Req.Test.json(conn, %{"participations" => participations})
    end)
  end

  # Captures every Discord post so the test can assert on what was sent.
  defp stub_discord do
    test_pid = self()

    Req.Test.stub(DaySummaryWorker, fn conn ->
      {:ok, body, conn} = Plug.Conn.read_body(conn)
      send(test_pid, {:discord, conn.host <> conn.request_path, Jason.decode!(body)["content"]})
      Plug.Conn.send_resp(conn, 204, "")
    end)
  end

  defp insert_team(event, name, usernames, webhook_url \\ @webhook) do
    team = Repo.insert!(%Team{team_name: name, webhook_url: webhook_url, event_id: event.id})
    Enum.each(usernames, &Repo.insert!(%Player{username: &1, team_id: team.id}))
    team
  end

  defp received_messages do
    Enum.map(received_posts(), fn {_url, content} -> content end)
  end

  defp received_posts do
    receive do
      {:discord, url, content} -> [{url, content} | received_posts()]
    after
      0 -> []
    end
  end

  describe "per team job" do
    test "cancels when enqueued without a team_id", %{event: event} do
      stub_discord()
      insert_team(event, "Team A", ["zezima"])

      assert {:cancel, {:missing_arg, "team_id"}} = perform_job(DaySummaryWorker, %{})

      assert all_enqueued() == []
      assert received_messages() == []
    end

    test "posts one message with every metric summary for its own team", %{event: event} do
      stub_wom([{"Zezima", 30}, {"Lynx Titan", 70}, {"Someone Else", 999}])
      stub_discord()

      team = insert_team(event, "Rum Runners", ["zezima", "lynx titan"])
      Repo.insert!(%Metric{metric_name: "zulrah", target: 200})
      Repo.insert!(%Metric{metric_name: "clue_scrolls_all", target: 50})

      assert :ok = perform_job(DaySummaryWorker, %{team_id: team.id})

      assert [content] = received_messages()

      # Header, both metrics, and only this team's players.
      assert content =~ "**Rum Runners**"
      assert content =~ "Zulrah"
      assert content =~ "Clue Scrolls All"
      assert content =~ "Progress: 100 / 200 (50.0%)"
      assert content =~ "1. Lynx Titan - 70"
      assert content =~ "2. Zezima - 30"
      refute content =~ "Someone Else"
    end

    test "posts nothing when WOM leaves out the gains", %{event: event} do
      stub_discord()

      team = insert_team(event, "Rum Runners", ["zezima"])
      Repo.insert!(%Metric{metric_name: "zulrah", target: 200})

      for body <- [%{"participations" => [%{"player" => %{"displayName" => "Zezima"}}]}, %{}] do
        Req.Test.stub(Yabet.WOM.Client, &Req.Test.json(&1, body))
        assert_raise MatchError, fn -> perform_job(DaySummaryWorker, %{team_id: team.id}) end
      end

      assert received_messages() == []
    end

    test "posts only the header when no metrics are configured", %{event: event} do
      stub_wom([{"Zezima", 30}])
      stub_discord()

      team = insert_team(event, "Rum Runners", ["zezima"])

      assert :ok = perform_job(DaySummaryWorker, %{team_id: team.id})
      assert received_messages() == ["# **Rum Runners**"]
    end

    test "splits into several messages when the summaries exceed Discord's limit", %{event: event} do
      stub_wom([{"Zezima", 30}])
      stub_discord()

      team = insert_team(event, "Rum Runners", ["zezima"])

      # Each summary is a bit over 100 characters, so 40 of them cannot fit in a
      # single 2000 character message.
      for index <- 1..40 do
        Repo.insert!(%Metric{metric_name: "metric_number_#{index}", target: 100})
      end

      assert :ok = perform_job(DaySummaryWorker, %{team_id: team.id})

      messages = received_messages()

      assert length(messages) > 1
      assert Enum.all?(messages, &(String.length(&1) <= 2000))
      assert hd(messages) =~ "**Rum Runners**"

      # Every metric made it into some message.
      combined = Enum.join(messages, "\n")
      for index <- 1..40, do: assert(combined =~ "Metric Number #{index}")
    end

    test "cancels instead of retrying when the team no longer exists", %{event: _event} do
      stub_discord()

      assert {:cancel, {:team_not_found, 123_456}} =
               perform_job(DaySummaryWorker, %{team_id: 123_456})

      assert received_messages() == []
    end

    test "posts to the team's own webhook url", %{event: event} do
      stub_wom([{"Zezima", 30}])
      stub_discord()

      team =
        insert_team(
          event,
          "Rum Runners",
          ["zezima"],
          "https://discord.example/api/webhooks/theirs"
        )

      Repo.insert!(%Metric{metric_name: "zulrah", target: 200})

      assert :ok = perform_job(DaySummaryWorker, %{team_id: team.id})

      assert [{"discord.example/api/webhooks/theirs", _content}] = received_posts()
    end

    test "cancels without posting when the team has no webhook url", %{event: event} do
      stub_wom([{"Zezima", 30}])
      stub_discord()

      team = insert_team(event, "Rum Runners", ["zezima"], nil)
      Repo.insert!(%Metric{metric_name: "zulrah", target: 200})

      assert {:cancel, {:missing_webhook_url, id}} =
               perform_job(DaySummaryWorker, %{team_id: team.id})

      assert id == team.id
      assert received_posts() == []
    end

    test "cancels without posting when the team's webhook url is blank", %{event: event} do
      stub_wom([{"Zezima", 30}])
      stub_discord()

      team = insert_team(event, "Rum Runners", ["zezima"], "")

      assert {:cancel, {:missing_webhook_url, _id}} =
               perform_job(DaySummaryWorker, %{team_id: team.id})

      assert received_posts() == []
    end
  end
end
