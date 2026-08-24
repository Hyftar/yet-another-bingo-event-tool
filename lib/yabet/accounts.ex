defmodule Yabet.Accounts do
  @moduledoc """
  Admin accounts and sessions.

  Deliberately small: players never sign up. Everything a player does happens in
  Discord, so the only accounts in the system belong to the handful of people who
  run events.

  ## Skeleton

  This domain has no resources yet. What goes here:

  TODO: `Yabet.Accounts.User` -- an admin account. Suggested attributes: email,
    hashed_password, confirmed_at, and (once teams are modelled) the set of
    events the admin is allowed to manage.
  TODO: `Yabet.Accounts.Token` -- required by `ash_authentication` for sessions
    and password resets.
  TODO: add `:ash_authentication` + `:ash_authentication_phoenix` to `mix.exs`
    and run `mix ash_authentication.install`; it generates both resources, the
    strategies and the migrations in one pass.
  TODO: decide the strategy. Discord OAuth is the obvious fit given the bot
    already lives there, and it removes the "invite a new admin" problem: an
    admin is whoever holds a role in the Discord server. Password auth is the
    fallback if we need accounts that are not tied to Discord.
  TODO: once a user resource exists, replace the placeholder in
    `YabetWeb.AdminAuth` with the real `ash_authentication_phoenix` plugs and
    `on_mount` hooks.
  """

  use Ash.Domain

  resources do
  end
end
