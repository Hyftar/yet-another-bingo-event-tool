defmodule Yabet.Bingo.PlayerDirectory do
  @moduledoc """
  Which Discord user has played on which OSRS accounts, over every event.

  A player is a Discord user here, where a `Yabet.Bingo.Participant` is one of them
  in one event. Put together from the registrations that stand and the ones that were
  taken back (`Yabet.Bingo.PastRegistration`). Participants from before registration
  went through Discord have nobody to be listed under, and are left out.

  An account is listed under one player only: whoever registered it last. A registration
  that stands goes before any that was taken back, so somebody who registers the account
  of another by mistake, and undoes it, does not end up with it.
  """

  alias Yabet.Bingo.Event
  alias Yabet.Bingo.Participant
  alias Yabet.Bingo.ParticipantAccount
  alias Yabet.Bingo.PastRegistration
  alias Yabet.Osrs.Account
  alias Yabet.Osrs.AccountName
  alias Yabet.Osrs.Username
  alias Yabet.Repo

  import Ecto.Query

  @typedoc "`removed_at` is nil for one that stands."
  @type registration :: %{
          osrs_account_id: Ash.UUID.t(),
          event_id: Ash.UUID.t(),
          event_name: String.t(),
          registered_at: DateTime.t(),
          removed_at: DateTime.t() | nil
        }

  @type user :: %{discord_user_id: String.t(), discord_username: String.t() | nil}

  @typedoc "An account, its registrations by this player and who else once registered it."
  @type match :: %{
          account: Account.t(),
          registrations: [registration()],
          others: [user()]
        }

  @type player :: %{
          discord_user_id: String.t(),
          discord_username: String.t() | nil,
          matches: [match()]
        }

  @doc """
  The players matching `query`, by name, and how many there are altogether.

  Looks at Discord names and ids, and at every name the accounts listed under them have had. An empty
  query matches everybody. Takes `:limit` and `:offset`.
  """
  @spec search(String.t(), keyword()) :: {[player()], non_neg_integer()}
  def search(query, opts \\ []) do
    found = query |> String.trim() |> users()

    page =
      from user in subquery(found),
        order_by: [
          asc_nulls_last: fragment("lower(?)", user.discord_username),
          asc: user.discord_user_id
        ],
        limit: ^Keyword.get(opts, :limit, 50),
        offset: ^Keyword.get(opts, :offset, 0)

    {page |> Repo.all() |> with_matches(), Repo.aggregate(subquery(found), :count)}
  end

  @doc "One player, or nil when nobody with that Discord id has ever registered."
  @spec get(String.t()) :: player() | nil
  def get(discord_user_id) do
    from(user in subquery(latest()), where: user.discord_user_id == ^discord_user_id)
    |> Repo.all()
    |> with_matches()
    |> List.first()
  end

  defp users(""), do: latest()

  defp users(query) do
    accounts = accounts_named(query)
    pattern = contains(query)

    named =
      from p in Participant,
        where: ilike(p.discord_username, ^pattern) or p.discord_user_id == ^query,
        where: not is_nil(p.discord_user_id),
        select: p.discord_user_id

    past =
      from r in PastRegistration,
        where: ilike(r.discord_username, ^pattern) or r.discord_user_id == ^query,
        select: r.discord_user_id

    owners = from o in subquery(owners(accounts)), select: o.discord_user_id

    from p in subquery(latest()),
      where:
        p.discord_user_id in subquery(named) or p.discord_user_id in subquery(past) or
          p.discord_user_id in subquery(owners)
  end

  # Who each of the accounts is listed under. In the order of `newest_first/1`.
  defp owners(accounts) do
    past =
      from r in PastRegistration,
        where: r.osrs_account_id in subquery(accounts),
        select: %{
          osrs_account_id: r.osrs_account_id,
          discord_user_id: r.discord_user_id,
          at: r.registered_at,
          past: true
        }

    all =
      from r in ParticipantAccount,
        join: p in Participant,
        on: p.id == r.participant_id,
        where: r.osrs_account_id in subquery(accounts) and not is_nil(p.discord_user_id),
        select: %{
          osrs_account_id: r.osrs_account_id,
          discord_user_id: p.discord_user_id,
          at: r.registered_at,
          past: false
        },
        union_all: ^past

    from r in subquery(all),
      distinct: r.osrs_account_id,
      order_by: [r.osrs_account_id, r.past, desc: r.at, asc: r.discord_user_id],
      select: %{discord_user_id: r.discord_user_id}
  end

  # Discord names change too, so the one to show is from the event joined last. A past
  # registration only has a say when a merge has left no participant to go by.
  defp latest do
    past =
      from r in PastRegistration,
        select: %{
          discord_user_id: r.discord_user_id,
          discord_username: r.discord_username,
          at: r.registered_at,
          past: true
        }

    all =
      from p in Participant,
        where: not is_nil(p.discord_user_id),
        select: %{
          discord_user_id: p.discord_user_id,
          discord_username: p.discord_username,
          at: p.joined_at,
          past: false
        },
        union_all: ^past

    from u in subquery(all),
      distinct: u.discord_user_id,
      order_by: [u.discord_user_id, is_nil(u.discord_username), u.past, desc: u.at],
      select: %{discord_user_id: u.discord_user_id, discord_username: u.discord_username}
  end

  defp accounts_named(query) do
    pattern = query |> Username.normalize() |> contains()

    from a in Account,
      left_join: n in AccountName,
      on: n.osrs_account_id == a.id,
      where: ilike(a.username, ^pattern) or ilike(n.username, ^pattern),
      select: a.id
  end

  defp contains(text), do: "%" <> String.replace(text, ~r/[\\%_]/, "\\\\\\0") <> "%"

  defp with_matches([]), do: []

  defp with_matches(users) do
    ids = Enum.map(users, & &1.discord_user_id)
    by_user = registrations(dynamic([user: u], u.discord_user_id in ^ids))
    account_ids = by_user |> Enum.map(& &1.osrs_account_id) |> Enum.uniq()

    accounts = accounts(account_ids)

    holders =
      dynamic([registration: r], r.osrs_account_id in ^account_ids)
      |> registrations()
      |> Enum.group_by(& &1.osrs_account_id)

    owners =
      Map.new(holders, fn {id, held} -> {id, hd(newest_first(held)).discord_user_id} end)

    by_user =
      by_user
      |> Enum.filter(&(owners[&1.osrs_account_id] == &1.discord_user_id))
      |> Enum.group_by(& &1.discord_user_id)

    names = holders |> Map.values() |> List.flatten() |> names()

    for user <- users do
      matches =
        by_user
        |> Map.get(user.discord_user_id, [])
        |> Enum.group_by(& &1.osrs_account_id)
        |> Enum.map(fn {account_id, registrations} ->
          %{
            account: Map.fetch!(accounts, account_id),
            registrations: newest_first(registrations),
            others: others(holders[account_id], user.discord_user_id, names)
          }
        end)
        |> Enum.sort_by(&hd(&1.registrations).registered_at, {:desc, DateTime})

      Map.put(user, :matches, matches)
    end
  end

  # Standing and past ones alike, `where` a condition on either.
  defp registrations(where) do
    standing =
      from r in ParticipantAccount,
        as: :registration,
        join: u in Participant,
        as: :user,
        on: u.id == r.participant_id,
        join: e in Event,
        on: e.id == r.event_id,
        where: not is_nil(u.discord_user_id),
        where: ^where,
        select: %{
          discord_user_id: u.discord_user_id,
          osrs_account_id: r.osrs_account_id,
          event_id: r.event_id,
          event_name: e.name,
          registered_at: r.registered_at
        }

    past =
      from r in PastRegistration,
        as: :registration,
        join: u in PastRegistration,
        as: :user,
        on: u.id == r.id,
        join: e in Event,
        on: e.id == r.event_id,
        where: ^where,
        select: %{
          discord_user_id: u.discord_user_id,
          osrs_account_id: r.osrs_account_id,
          event_id: r.event_id,
          event_name: e.name,
          registered_at: r.registered_at,
          removed_at: r.removed_at
        }

    Enum.map(Repo.all(standing), &Map.put(&1, :removed_at, nil)) ++ Repo.all(past)
  end

  defp accounts(ids) do
    names = Ash.Query.sort(AccountName, valid_from: :desc)

    Account
    |> Ash.Query.for_read(:with_ids, %{ids: ids})
    |> Ash.Query.load(names: names)
    |> Ash.read!()
    |> Map.new(&{&1.id, &1})
  end

  defp names(registrations) do
    ids = registrations |> Enum.map(& &1.discord_user_id) |> Enum.uniq()

    from(user in subquery(latest()), where: user.discord_user_id in ^ids)
    |> Repo.all()
    |> Map.new(&{&1.discord_user_id, &1.discord_username})
  end

  defp others(holders, discord_user_id, names) do
    for id <- holders |> Enum.map(& &1.discord_user_id) |> Enum.uniq(), id != discord_user_id do
      %{discord_user_id: id, discord_username: names[id]}
    end
  end

  # One that stands goes before one taken back, whichever was made first.
  defp newest_first(registrations) do
    registrations
    |> Enum.sort_by(& &1.discord_user_id)
    |> Enum.sort_by(& &1.registered_at, {:desc, DateTime})
    |> Enum.sort_by(&(&1.removed_at != nil))
  end
end
