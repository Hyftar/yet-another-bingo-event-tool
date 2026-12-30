# YABET: _Yet Another Bingo Event Tool_

Bingo Events tools and utilities for Old School RuneScape.

Players can register for a competition and submit their drops from Discord. Progress for
metric-based bingo tiles is pulled from [Wise Old Man](https://wiseoldman.net). The web app
is mostly admin-facing to keep things simple for participants and to allow participants
to register without having to click on a sketchy link.

## Stack

| Piece       | What                                           |
| ----------- | ---------------------------------------------- |
| Web backend | Phoenix 1.8, Ash 3 and LiveView 1.2 frameworks |
| Front-end   | Tailwind CSS v4 and daisyUI 5                  |
| Database    | PostgreSQL 17                                  |

## Running the web app

The nix shell pins the Elixir/OTP pair. Anything else on your `PATH` will be a
different OTP major and will corrupt `_build`, so run mix through direnv:

```sh
direnv allow  # once
make setup    # deps, asset toolchain, database
make start    # iex + phx.server on http://localhost:4000
```

`make setup` needs Docker for the database (`make boot-db` on its own boots just that).

## Deploying (Docker Swarm)

Every push to `main` is built and deployed by GitHub Actions
(`.github/workflows/deploy.yml`): the image goes to
`ghcr.io/hyftar/yet-another-bingo-event-tool`, and `deploy/stack.yaml` runs it on the
server's Docker Swarm with PostgreSQL. The app runs its migrations on start. An update that
does not become healthy is rolled back and fails the workflow, but its migrations stay.

The key GitHub holds can do nothing on the server but run its `bingo-deploy` script (in the
server's NixOS configuration), and that only deploys commits on `main`. It pulls the image
without logging in, so the package has to be public (Package settings, Change visibility).
A new setting has to be added to that script too, which refuses names it does not know.

The settings are in the `Production` environment (Settings, Environments). After changing
one, run the workflow again from the Actions tab. The logs of a public repository are
public, and only secrets are hidden in them.

| Secret                  |                                                                  |
| ----------------------- | ---------------------------------------------------------------- |
| `DEPLOY_HOST`           | Address of the server, reachable from the internet over SSH      |
| `DEPLOY_SSH_KEY`        | Private key without a passphrase, of the deploy user below       |
| `DB_USER`, `DB_NAME`    | The database, created on the first deploy                        |
| `DB_PASSWORD`           | Its password. Only the first deploy sets it, see below           |
| `SECRET_KEY_BASE`       | Signs cookies, 64 characters or more (`mix phx.gen.secret`)      |
| `TOKEN_SIGNING_SECRET`  | Signs admin sessions, likewise                                   |
| `CLOAK_KEY`             | Encrypts secrets in the database: 32 random bytes in base64      |
| `DISCORD_BOT_TOKEN`     | Blank runs the web pages without the bot                         |
| `WOM_API_KEY`           | Optional, raises the rate limit                                  |

| Variable                                |                                                                                          |
| --------------------------------------- | ---------------------------------------------------------------------------------------- |
| `PHX_HOST`                              | The domain, also used in the links the bot posts                                         |
| `PHX_SCHEME`, `PHX_PORT`                | `https` and `443` unless set                                                             |
| `PHX_CHECK_ORIGIN`                      | Every address allowed for live updates, comma separated, if there is more than the domain |
| `WOM_COMPETITION_ID`                    | The competition posted in the nightly summaries                                          |
| `DEPLOY_HOST_KEY`                       | The server's public key: `cat /etc/ssh/ssh_host_ed25519_key.pub` on it                   |
| `DEPLOY_USER`, `DEPLOY_PORT`            | `bingo-deploy` and `22` unless set                                                       |
| `APP_PORT`                              | Published on the server, `4001` unless set (Subcipher has 4000)                          |

PostgreSQL keeps the password it was first started with, so to change `DB_PASSWORD` later,
change it in the database as well (`ALTER USER`).

Generate `CLOAK_KEY` with `head -c 32 /dev/urandom | base64`, and keep a copy apart from the
database backups. The verification codes of the Wise Old Man competitions and clans, which
are settings of each event, are encrypted with it: with another key they cannot be read and
have to be entered again.

The reverse proxy forwards the domain to `yabet_app:4000` over the `cia-overlay` network.
With Caddy:

```
bingo.example.com {
  reverse_proxy yabet_app:4000
}
```

A new database is empty, so after the first deploy, from a machine with a Docker context for
the server (`subcipher-server`, or set `DEPLOY_CONTEXT`):

```sh
make create-admin   # the first account; everybody after that is invited
make import-items   # the item list, from the OSRS Wiki
```

## The Discord bot

Its role in the server needs these permissions:

| Permission                                                                          | For                                              |
| ----------------------------------------------------------------------------------- | ------------------------------------------------ |
| View Channels, Send Messages, Embed Links, Attach Files, Read Message History        | Announcements and boards                         |
| Manage Channels                                                                     | Creating a private channel for each team         |
| Manage Roles                                                                        | Letting players into their team's channel, and out |

The last two are only used for team channels, which are created from the teams tab of an
event. The bot can only give players permissions that it has itself, so the channels need the
first row as well.

The bot token belongs to one running copy. A development server started with the same
`DISCORD_BOT_TOKEN` answers the same commands, out of its own database: give development
a bot of its own, or no token.

## Wise Old Man competitions

Metric goals are read from a [Wise Old Man](https://wiseoldman.net) competition. The
settings of an event have a button that creates it, with the teams and their players in it.
It then follows the event: its name and dates, the teams, and who is on them.

To create it under a clan, fill in the clan's ID (the number in the address of its page on
Wise Old Man) and its verification code first. That code can change anything about the clan,
so it is encrypted like the others, and never shown again.

A competition that was made elsewhere can be used by filling in its own ID instead. The app
then only reads it, and has its players refreshed if it has the verification code.
