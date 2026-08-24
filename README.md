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
| Database    | PostgreSQL 16                                  |

## Running the web app

The nix shell pins the Elixir/OTP pair. Anything else on your `PATH` will be a
different OTP major and will corrupt `_build`, so run mix through direnv:

```sh
direnv allow  # once
make setup    # deps, asset toolchain, database
make start    # iex + phx.server on http://localhost:4000
```

`make setup` needs Docker for the database (`make boot-db` on its own boots just that).
