# Populates the database. Run with:
#
#     mix run priv/repo/seeds.exs
#
# Or through `mix ecto.setup`, which calls it. Idempotent, so running it twice is
# harmless.

require Logger

alias Yabet.Accounts

# The bootstrap admin.
#
# Username and password are both "admin". That is fine for exactly one purpose:
# getting far enough into a fresh install to invite a real admin. It is a
# published default, so treat the credential as public knowledge.
#
# Only seeded when there are no accounts at all. Once a real admin exists this is
# a no-op, which is what stops `mix ecto.setup` against an existing database from
# quietly re-opening a door someone deliberately closed. The underlying
# `:bootstrap_admin` action enforces the same rule itself, so this is belt and
# braces.
if Accounts.admin_count() == 0 do
  {:ok, _admin} =
    Accounts.bootstrap_admin(%{username: "admin", password: "admin"}, authorize?: false)

  Logger.warning("""

  Seeded the bootstrap admin account.

      username: admin
      password: admin

  This is a published default, so anyone who can reach the app can sign in as an
  admin until it is replaced:

    1. sign in at /log-in
    2. invite yourself a real account from /app/admins
    3. redeem that invite, then delete the "admin" account

  """)
else
  Logger.info("Seeds: admin accounts already exist, leaving them alone")
end
