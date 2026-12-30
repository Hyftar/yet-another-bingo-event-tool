defmodule Yabet.WomCompetitionStub do
  @moduledoc """
  A Wise Old Man that has one competition at most, and is as strict about it as the real
  one: about who may change it, about when it starts, and about its teams.

  Reports every request to the test as `{:wom, method, path, body}`. It knows the
  accounts in the database by their ids, and makes up anybody else on the spot.
  """

  @id 4321
  @code "111-222-333"

  def id, do: @id
  def code, do: @code

  @doc "`:groups` maps group ids to their codes, and `:players` usernames to their ids."
  def setup(opts \\ []) do
    test_pid = self()

    state =
      ExUnit.Callbacks.start_supervised!(
        {Agent,
         fn ->
           %{
             competition: nil,
             groups: Map.new(opts[:groups] || []),
             players: Map.new(opts[:players] || []),
             answers: %{}
           }
         end}
      )

    Req.Test.stub(Yabet.WOM.Client, fn conn ->
      {:ok, raw, conn} = Plug.Conn.read_body(conn)
      body = if raw == "", do: nil, else: Jason.decode!(raw)
      path = String.replace_prefix(conn.request_path, "/v2", "")
      send(test_pid, {:wom, conn.method, path, body})

      case Agent.get_and_update(state, &answer(&1, {conn.method, path, body})) do
        :lost -> Req.Test.transport_error(conn, :timeout)
        {status, answer} -> conn |> Plug.Conn.put_status(status) |> Req.Test.json(answer)
      end
    end)

    state
  end

  def competition(state), do: Agent.get(state, & &1.competition)
  def forget(state), do: Agent.update(state, &%{&1 | competition: nil})
  def rename(state, id, name), do: Agent.update(state, &do_rename(&1, id, name))

  @doc "Has a player go on under another id, by the same name."
  def merge(state, id, into) do
    Agent.update(state, fn state ->
      participations =
        for participation <- state.competition["participations"] do
          update_in(participation, ["player", "id"], &if(&1 == id, do: into, else: &1))
        end

      players =
        Map.new(state.players, fn {name, known} ->
          {name, if(known == id, do: into, else: known)}
        end)

      %{
        state
        | players: players,
          competition: Map.put(state.competition, "participations", participations)
      }
    end)
  end

  @doc """
  Has the next requests of a method answered with `{status, body}` instead. `:lost` does
  what is asked, but the answer never arrives.
  """
  def fail(state, method, answer) do
    Agent.update(state, &put_in(&1, [:answers, method], answer))
  end

  def work(state), do: Agent.update(state, &%{&1 | answers: %{}})

  defp answer(state, {method, _path, _body} = request) do
    case state.answers[method] do
      nil ->
        handle(request, state)

      :lost ->
        {_answer, state} = handle(request, state)
        {:lost, state}

      answer ->
        {answer, state}
    end
  end

  defp handle({"POST", "/competitions", body}, state) do
    now = DateTime.utc_now()

    cond do
      not DateTime.after?(time(body["startsAt"]), now) ->
        {refusal(400, "COMPETITION_DATES_IN_THE_PAST"), state}

      body["groupId"] && is_nil(state.groups[body["groupId"]]) ->
        {refusal(404, "GROUP_NOT_FOUND"), state}

      body["groupId"] && state.groups[body["groupId"]] != body["groupVerificationCode"] ->
        {refusal(403, "INCORRECT_GROUP_VERIFICATION_CODE"), state}

      error = invalid(body) ->
        {error, state}

      true ->
        state = put(state, %{"id" => @id, "type" => "team", "groupId" => body["groupId"]}, body)
        {{201, %{"verificationCode" => @code, "competition" => state.competition}}, state}
    end
  end

  defp handle({"GET", "/groups/" <> _rest, _body}, state) do
    {{200, List.wrap(state.competition)}, state}
  end

  defp handle(_request, %{competition: nil} = state) do
    {refusal(404, "COMPETITION_NOT_FOUND"), state}
  end

  defp handle({"GET", _path, _body}, state), do: {{200, state.competition}, state}

  defp handle({method, _path, body}, state) do
    expected = state.groups[state.competition["groupId"]] || @code

    cond do
      body["verificationCode"] != expected ->
        {refusal(403, "INCORRECT_VERIFICATION_CODE"), state}

      method == "DELETE" ->
        {{200, %{"message" => "Successfully deleted"}}, %{state | competition: nil}}

      error = invalid(body) ->
        {error, state}

      true ->
        state = put(state, state.competition, body)
        {{200, state.competition}, state}
    end
  end

  defp invalid(body) do
    teams = body["teams"] || []
    names = Enum.map(teams, &String.downcase(&1["name"]))
    players = Enum.flat_map(teams, & &1["participants"])

    cond do
      Enum.any?(teams, &(&1["participants"] == [] or String.length(&1["name"]) > 30)) ->
        refusal(400, "VALIDATION_ERROR")

      body["title"] && String.length(body["title"]) > 50 ->
        refusal(400, "VALIDATION_ERROR")

      names != Enum.uniq(names) ->
        refusal(400, "DUPLICATE_TEAM_NAMES_FOUND")

      players != Enum.uniq(players) ->
        refusal(400, "DUPLICATE_USERNAMES_FOUND")

      true ->
        nil
    end
  end

  defp put(state, competition, body) do
    players =
      for %{"participants" => names} <- body["teams"] || [],
          name <- names,
          reduce: state.players do
        known ->
          Map.put_new_lazy(known, name, fn -> registered(name) || 900_000 + map_size(known) end)
      end

    changes =
      Map.new(Map.take(body, ~w(title startsAt endsAt metrics teams)), fn
        {"metrics", metrics} ->
          {"metrics", Enum.map(metrics, &%{"metric" => &1, "weight" => 1})}

        {"teams", teams} ->
          {"participations",
           for %{"name" => team, "participants" => names} <- teams, name <- names do
             %{"teamName" => team, "player" => %{"id" => players[name], "username" => name}}
           end}

        other ->
          other
      end)

    %{state | competition: Map.merge(competition, changes), players: players}
  end

  # Our accounts were read from WOM, so it knows them by the same id.
  defp registered(name) do
    Yabet.Osrs.Account
    |> Ash.read!()
    |> Enum.find_value(&(&1.username == name && &1.wom_player_id))
  end

  defp do_rename(state, id, name) do
    players =
      state.players |> Map.reject(fn {_name, known} -> known == id end) |> Map.put(name, id)

    participations =
      for participation <- state.competition["participations"] do
        if participation["player"]["id"] == id,
          do: put_in(participation, ["player", "username"], name),
          else: participation
      end

    %{
      state
      | players: players,
        competition: Map.put(state.competition, "participations", participations)
    }
  end

  defp time(text) do
    {:ok, time, 0} = DateTime.from_iso8601(text)
    time
  end

  defp refusal(status, code), do: {status, %{"code" => code, "message" => code}}
end
