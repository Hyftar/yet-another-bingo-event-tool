This is a web application written using the Phoenix web framework, backed by Ash.

## Project guidelines

- **Run every mix command through direnv**: `direnv exec . mix <task>`. The project needs the OTP/Elixir pair pinned in `nix/flake.nix`; the OTP on the default PATH is a different major version and mixing them corrupts `_build`
- **No emojis** anywhere: not in code, comments, commit messages, or user-facing copy
- **Every user-facing string goes through Gettext with a domain**: `dgettext("<domain>", "...")`, never bare `gettext/1`. Domains are one per page or concern -- `landing`, `layout`, `auth`, `admins`, `dashboard`, `items`, `submissions`, `events`, `teams`, `boards` (the public ones), `bingo` (shared vocabulary: statuses, teams, tiles, dates), `components` (core_components), `errors` (changeset/error copy). Interpolate with `%{binding}`, never `#{}`; gettext needs a literal msgid. Never put translated copy in a module attribute -- it would freeze at compile time; use a function clause instead. Run `make i18n-sync` after adding strings
- The data layer is **Ash**: `Yabet.Bingo` (events, teams, participants, boards, submissions), `Yabet.Osrs` (the Wise Old Man mirror: accounts, name history, stat snapshots; plus items, from the OSRS Wiki), `Yabet.Accounts` (admin auth, still empty). New models are Ash resources, not bare Ecto schemas; migrations come from `mix ash.codegen <name>`, not hand-written files. **Always read a generated migration before running it** -- the generator has no snapshot for the pre-Ash tables and will happily try to `CREATE TABLE teams` over live data
- The pre-Ash schemas in `lib/yabet/schemas/` are legacy. `Team` still backs the summary workers; `Player` is superseded by `Yabet.Bingo.Participant` plus `Yabet.Osrs.Account`
- `osrs_account_names` and `osrs_account_snapshots` are **temporal tables**: `[valid_from, valid_to)` with a null `valid_to` on the current row, and a GiST exclusion constraint forbidding overlaps. Use `tsrange`, not `tstzrange` -- Ecto's `:utc_datetime_usec` is `timestamp WITHOUT time zone`, and `tstzrange` over it is not IMMUTABLE so Postgres rejects the index. Any write that opens an interval must close the previous one in the same transaction
- **WOM sends `-1` as a sentinel id** on records it has not persisted (snapshots read live from the hiscores, for one). Never store one as an identifier: it is not unique, and treating it as one makes the first row to arrive claim it globally and every later row look already-recorded
- **Items are imported by hand**, with `mix yabet.import_items` (`make import-items` for the deployed app), whenever the game adds something a board needs. Never edit `osrs_items` rows: the next import puts them back. What counts as obtainable is decided by the wiki categories listed in `Yabet.Osrs.Items.Import`
- **Item icons come from our own copy, through `Yabet.Osrs.ImageStore`**: it saves one from the wiki the first time it is shown, and `RefreshItemImageWorker` replaces it once it is a month old. Templates use `<.item_image file={item.image} />` (`/item-images/:file_name`, public and without a session); never point a page at the wiki's own images
- **A tile is completed by a tree of `Yabet.Bingo.Requirement`s**, whose root is a group created with the tile. Move nodes only through `Yabet.Bingo.move_requirement/4`, which locks the tile and refuses cycles. Nothing about progress is stored: `Yabet.Bingo.Scoreboard` derives it from approved submissions, `TeamMetricGain` rows and `TileOverride`s, so never cache a "completed" flag
- **Move tiles only through `Yabet.Bingo.ArrangeTiles`**, never by updating a `row` or `column` directly: it locks the board, and gets around the unique index on a board's squares, which refuses two tiles trading places one update at a time
- **Read an event's `phase`, not its `status`**, to know whether it is live. `status` is where an admin last left it; `phase` is a calculation that follows the dates too (an open event is running from its `starts_at`, and any event is finished from its `ends_at`), and has to be loaded
- **Player strength comes from `Yabet.Bingo.Roster`**, out of the newest snapshot of each account, never from a stored score. A participant with no snapshot is `nil`, not zero. Boss kills are compared boss by boss (`boss_score`), since a raw sum would only ever measure the quickest boss. An item goal is tied to bosses through its collection log pages, in `Yabet.Osrs.BossLog`: a new boss needs a line there and in `Yabet.Osrs.Metric`
- **How active a player is comes from `Yabet.Osrs.Activity`**: the recent days an account gained experience on, kept apart from the days nobody looked. Unknown is `nil`, never zero. WOM only takes that request by name, so `SyncActivityWorker` is queued by `RefreshAccountWorker` alone, right after the name was confirmed
- **Admin actions should be as reversible as possible**: build the way back along with the action (`:finish` and `:reopen`, `RemovedRequirement.remove/2` and `restore/2`) rather than a warning that there is none
- **Who has played on which OSRS account, over every event, comes from `Yabet.Bingo.PlayerDirectory`** (`/app/players`). It lists an account under one player only, whoever registered it last, and a registration that stands goes before any that was taken back. Deleting a `ParticipantAccount` leaves a `PastRegistration` behind; do not delete one in a way that skips its `:destroy` action
- **Wise Old Man does not notice renames by itself**: somebody has to report them (its RuneLite plugin, its website, or `Yabet.Osrs.NameChanges.submit/2`). Until then the new name is another player to it, with another id. Never report one automatically: it is public and cannot be taken back
- **A submission's `team_id` is copied when it arrives**, not read through the participant, so moving a player does not move points they already earned
- Screenshots are copied into Postgres on `/submit`, because Discord's attachment links expire. Their content type comes from the bytes (`Yabet.Discord.Screenshot`), never from the file name: they are served from our own origin
- **Starting the app with `DISCORD_BOT_TOKEN` set connects a live bot** and overwrites the server's slash commands. Mix tasks that only need the database should start the repo alone, as `mix yabet.import_items` does
- `Ash.transact/3` refuses options it does not know, `:actor` included, so do not hand it the `opts` a function was called with
- Accounts are keyed on `wom_player_id`, never on a name. That is what keeps history continuous across renames, and keeps two accounts apart when one takes over the other's RSN
- **Admin auth is `ash_authentication`, username and password, no email.** `Yabet.Accounts.User` has no email attribute and must not gain one: the app sends no mail, so password reset and confirmation do not exist. Someone who forgets their password gets a fresh invitation
- **Production is a Docker Swarm stack**: `deploy/stack.yaml`, built and deployed by `.github/workflows/deploy.yml` on every push to `main`, with the settings of the `Production` environment on GitHub (see the README). `docker-compose.yml` is only the development database. A variable the app reads at runtime has to be added to `deploy/stack.yaml`, that workflow, `scripts/deploy.sh` and the `bingo-deploy` script in the server's own configuration, as a secret if strangers must not read it (the logs are public), and may arrive blank rather than missing. Old and new run side by side during an update, so a migration must not break the version before it
- **The app is invite-only.** `registration_enabled? false` means the password strategy generates no register action, so there is nothing a register page could call -- do not add one. Accounts are created only by `:accept_invitation`, or by `:bootstrap_admin` on a completely empty database (`make create-admin` in production)
- **Sign in through `Yabet.Accounts.sign_in/2`**, never by calling the sign-in action directly. Going direct skips the authentication-interaction context (so the read policy filters the query to nothing and every attempt fails) and skips minting the session token (so the session ends up holding nothing)
- Creating a user does not produce a session token; only signing in does. After `:accept_invitation`, sign in with the credentials just chosen rather than passing the returned record to `store_in_session/2`
- `Yabet.Repo` is an `AshPostgres.Repo`; plain Ecto queries still work through it
- **The web UI is admin-only, except for `/boards/:id`** (`YabetWeb.PublicBoardLive`), which shows an event's board to anybody with the link, a tab per team (`?team=`). It must not give away a draft, or the tiles of an event that has not started. Its sidebar (`YabetWeb.BingoComponents.TilePanel`) renders from the scoreboard already loaded, so clicking around costs no queries. It follows `Yabet.Bingo.BoardNotifier`: a resource that can change what a board shows needs that notifier, and a bulk action on one needs `notify?: true`. Everything else player-facing happens in Discord
- **The board players see is drawn twice**: `YabetWeb.BingoComponents.SlimBoard` for the page and `Yabet.Bingo.BoardImage` for the Discord updates. Both go by `Scoreboard.progress/3` and `Yabet.Bingo.TileImage`; change the colours in both. `Yabet.Png` is plain Elixir because the deploy host cannot be trusted with precompiled image libraries
- **Secrets in the database are encrypted with `AshCloak`** (`Yabet.Vault`, keyed by `CLOAK_KEY` in production), as `Yabet.Bingo.Event`'s `wom_verification_code` is. Never list one in `decrypt_by_default`, send it to the browser, log it, or put it in a job's arguments. Forms only say whether one is saved, and blank keeps it. Add its name to `:filter_parameters` in `config/config.exs`, both plain and followed by `%5D`
- **Cron expressions that admins write go through `Yabet.Cron`**, never straight to `Oban.Cron.Expression`: Oban's steps through a named timezone are an hour out across a daylight saving change
- **The Discord bot is a gateway bot** (`lib/yabet/discord/`), not an HTTP interactions endpoint: nothing has to be publicly reachable, and message attachments will be available when drop submissions land. `:nostrum` is `runtime: false` and an included application, so OTP loads it without starting it -- nostrum raises at boot with no token, which would take `mix test` down. `Yabet.Discord.children/0` returns its tree only when `DISCORD_BOT_TOKEN` is set, and `config/runtime.exs` never sets it in test: a suite that connected would overwrite the real server's slash commands and answer real players
- **Never call `Nostrum.*` outside `Yabet.Discord.Api.Nostrum` and `Yabet.Discord.Invocation`.** Everything else goes through the `Yabet.Discord.Api` behaviour, which is swapped for `Yabet.Discord.Api.Stub` in test. That is the only reason the command handlers are testable at all, since there is no gateway in test
- **A team's Discord channel goes through `Yabet.Bingo.TeamChannel`.** `discord_channel_id` is the one in use, whoever made it; `discord_created_channel_id` is the one the app made, and the only one whose members it may change or that it may delete. Players follow their team in and out of it through `Yabet.Bingo.Changes.SyncChannelAccess`, so do not move one in a way that skips the actions of `Participant`
- **An event's Wise Old Man competition goes through `Yabet.Bingo.EventCompetition`.** As with team channels, `wom_competition_id` is the one in use and `wom_created_competition_id` the one the app made, and only that one may be changed or deleted. For a competition of a group (what players call a clan) WOM only takes the code of the **group**, not the one it answers the creation with, so that is what is saved as `wom_verification_code`. `wom_created_verification_code` is a copy that the settings form cannot overwrite: WOM never gives a code twice
- **The competition follows the event through `Yabet.Bingo.CompetitionNotifier`**: a resource that decides who plays on which team needs that notifier, and a bulk action on one needs `notify?: true`. `Yabet.Bingo.CompetitionPlan` compares by WOM player id and sends only what differs. Never send our name for a player who is in the competition already: after a rename WOM would take them out and put a stranger in. Competitions are public, so the metrics on the board are left out until the event is running
- **Board updates have two audiences**: every board in the event's announcement channel (`PostBoardUpdateWorker`), and a team's own board in its own channel (`PostTeamBoardUpdateWorker`). A team without a cron expression follows the event's, even when the event's own updates are off: `BoardUpdateSchedule.for_team/2`
- Decide whether a refusal from Discord is worth a retry with `Yabet.Discord.Failure`, not by matching on nostrum's error struct
- Commands are registered **per guild**, on every `GUILD_AVAILABLE` (connecting) and `GUILD_CREATE` (invited while connected), by bulk overwrite. Guild commands appear instantly where global ones take up to an hour, and re-registering on connect means the set Discord shows is always whatever `Yabet.Discord.Commands.definitions/0` says
- Interactions must be acknowledged within **three seconds** and registering hits WOM, so `Yabet.Discord.Consumer` always defers first and edits the response afterwards. Do not answer a command inline. Answers are ephemeral (only the caller sees them), which only the deferral can decide, not the edit
- **The optional "someone else" argument on `/register` and `/unregister` is gated on Discord's Manage Guild permission** (`Yabet.Discord.Permissions`), and fails closed: an uncached guild or a DM means no. It also decides `force:`, which is what lets an organiser act after registration has closed
- Bot copy goes through `dgettext("discord", ...)` like everything else. The locale comes from the interaction (`Yabet.Discord.Locale`), which is the only locale signal a player has. Command _descriptions_ are registered once, so they carry `description_localizations` instead
- Background work is Oban (`lib/yabet/workers/`); Wise Old Man access goes through `Yabet.WOM`
- **Everything is stored in UTC, and rendered through `Yabet.Utils.DateTime`.** Never reach for `Calendar.strftime/2`: it hardcodes English month names and a fixed word order, so anything it formats stays English in French. `format_datetime/2` and `format_range/3` use CLDR _skeletons_ (`:MMMdHm`, `:MMMd`, `:yMMMd`) through `Yabet.Cldr`, which is what lets the locale pick the order -- `Aug 18, 18:00` against `18 aout, 18:00`. A literal CLDR pattern would keep English order and is the same bug
- **Timezone conversion goes through `Yabet.Timezone`** (the standard library plus `:tzdata`; Timex gets `Etc/GMT+5` backwards), never inline. Zone names arrive from browsers and forms, so they are untrusted: `known?/1` or the `{:error, :unknown_time_zone}` decides, and `to_utc/2` refuses an hour DST skipped rather than inventing one. `:tzdata`'s runtime autoupdate is disabled (see `config/config.exs`), so IANA updates come with `mix deps.update tzdata`
- **The timezone an admin page renders in comes from the browser**: in the socket's connect params (`assets/js/app.js`), and again from a colocated hook in `YabetWeb.Layouts.Admin` pushes `Intl.DateTimeFormat().resolvedOptions().timeZone`, and `YabetWeb.BrowserTimezone` (an `on_mount` on the admin `live_session`) validates it and assigns `@timezone`. Pass that to every date call in an admin template. The first static render is always UTC, because no JS has run yet
- `:gettext` carries `override: true` for Timex, which still requires `~> 0.26`. Timex is already on the modern `use Gettext, backend:` API, so 1.0 works; only its version requirement is stale
- Try to keep modules small and focused on a single responsibility. Avoid monolithic modules that do too much.
- Avoid adding utility functions to modules; create new modules to encapsulate the utility logic.
- **No `.html.heex` files: every template is a `~H` sigil in its module**, including the root layout (`YabetWeb.Layouts.root/1`) and the controller pages (`YabetWeb.PageHTML.home/1` and friends). Nothing calls `embed_templates/1`. A `~H` sigil is uppercase, so `#{}` and `\` reach HEEx untouched and `~p"/invite/#{@token}"` still works; the only sequence that cannot appear in one is a literal `"""`
- **One shared component per file**, under `lib/yabet_web/components/bingo_components/`, in a module named after it (`YabetWeb.BingoComponents.EventCard` holds `event_card/1`). Every one of them is imported in `yabet_web.ex`'s `html_helpers`, so templates still call `<.event_card />`; add the import when you add a component. `core_components.ex` is the generated Phoenix module and stays as it is. Display formatting (`format_datetime/1`, `format_range/2`, `tile_progress/2`) lives in `YabetWeb.BingoFormat`, not on a component module

## Phoenix guidelines

- Use the `precommit` alias when you are done with all changes and fix any pending issues. The nix shell exports `MIX_ENV`, which overrides the task's preferred env, so it has to be run as `direnv exec . env MIX_ENV=test mix precommit`
- Use the already included and available `:req` (`Req`) library for HTTP requests, **avoid** `:httpoison`, `:tesla`, and `:httpc`. Req is included by default and is the preferred HTTP client for Phoenix apps
- For LiveView pages and components, always have the `render/1` function after other lifecycle callbacks (`mount/2`, `handle_params/3`, etc.) and place other function components after it. Functions that return HEEX templates should always be at the end of the module.

### Phoenix v1.8 guidelines

- **Always** begin your LiveView templates with a layout wrapper around all inner content. In this project that is `<Layouts.Admin.shell flash={@flash} current_user={@current_user} ...>` (`lib/yabet_web/components/layouts/admin.ex`) for anything under `/app`, and `<Layouts.Landing.shell flash={@flash}>` (`.../layouts/landing.ex`) for public pages. `YabetWeb.Layouts` itself only holds the root layout and what both shells share (`flash_group/1`, `theme_toggle/1`)
- The `MyAppWeb.Layouts` module is aliased in the `my_app_web.ex` file, so you can use it without needing to alias it again
- Anytime you run into errors with no `current_scope` assign:
  - You failed to follow the Authenticated Routes guidelines, or you failed to pass `current_scope` to `<Layouts.Landing.shell>`
  - **Always** fix the `current_scope` error by moving your routes to the proper `live_session` and ensure you pass `current_scope` as needed
- Phoenix v1.8 moved the `<.flash_group>` component to the `Layouts` module. You are **forbidden** from calling it outside of `layouts.ex` and the two shells, which reach it as `<Layouts.flash_group flash={@flash} />`
- Out of the box, `core_components.ex` imports an `<.icon name="hero-x-mark" class="w-5 h-5"/>` component for hero icons. **Always** use the `<.icon>` component for icons, **never** use `Heroicons` modules or similar
- **Always** use the imported `<.input>` component for form inputs from `core_components.ex` when available. `<.input>` is imported and using it will save steps and prevent errors
- If you override the default input classes (`<.input class="myclass px-2 py-1 rounded-lg">)`) class with your own values, no default classes are inherited, so your
  custom classes must fully style the input

### JS and CSS guidelines

- **Use Tailwind CSS classes and custom CSS rules** to create polished, responsive, and visually stunning interfaces.
- Tailwindcss v4 **no longer needs a tailwind.config.js** and uses a new import syntax in `app.css`:

      @import "tailwindcss" source(none);
      @source "../css";
      @source "../js";
      @source "../../lib/my_app_web";

- **Always use and maintain this import syntax** in the app.css file for projects generated with `phx.new`
- **Never** use `@apply` when writing raw css
- This project **does** use daisyUI (v5) on top of Tailwind v4. Reach for daisyUI classes (`card`, `btn`, `badge`, `tabs`, `alert`, ...) and the semantic theme colours (`primary`, `base-100`, `base-content`, `warning`, ...) rather than hard-coded colours, so both themes in `app.css` keep working
- The Tailwind CLI comes from `assets/node_modules` (`assets/package.json`), not from the standalone binary `mix tailwind.install` downloads: that binary needs AVX2 and the deploy host's CPU does not have it. Two consequences: `mix assets.setup` runs `npm install`, so the build needs Node, and `@plugin` directives in `app.css` must point at a package's **ESM** build (`daisyui/packages/bundle/daisyui.mjs`, not `.../daisyui`) -- the CJS build loads as `{ default: plugin }` and Tailwind rejects it with "does not accept options"
- Out of the box **only the app.js and app.css bundles are supported**
  - You cannot reference an external vendor'd script `src` or link `href` in the layouts
  - You must import the vendor deps into app.js and app.css to use them
  - **Never write inline <script>custom js</script> tags within templates**

### UI/UX & design guidelines

- **Produce world-class UI designs** with a focus on usability, aesthetics, and modern design principles
- Implement **subtle micro-interactions** (e.g., button hover effects, and smooth transitions)
- Ensure **clean typography, spacing, and layout balance** for a refined, premium look
- Focus on **delightful details** like hover effects, loading states, and smooth page transitions

<!-- usage-rules-start -->

<!-- phoenix:elixir-start -->

## Elixir guidelines

- Elixir lists **do not support index based access via the access syntax**

  **Never do this (invalid)**:

      i = 0
      mylist = ["blue", "green"]
      mylist[i]

  Instead, **always** use `Enum.at`, pattern matching, or `List` for index based list access, ie:

      i = 0
      mylist = ["blue", "green"]
      Enum.at(mylist, i)

- Elixir variables are immutable, but can be rebound, so for block expressions like `if`, `case`, `cond`, etc
  you _must_ bind the result of the expression to a variable if you want to use it and you CANNOT rebind the result inside the expression, ie:

      # INVALID: we are rebinding inside the `if` and the result never gets assigned
      if connected?(socket) do
        socket = assign(socket, :val, val)
      end

      # VALID: we rebind the result of the `if` to a new variable
      socket =
        if connected?(socket) do
          assign(socket, :val, val)
        end

- **Never** nest multiple modules in the same file as it can cause cyclic dependencies and compilation errors
- **Never** use map access syntax (`changeset[:field]`) on structs as they do not implement the Access behaviour by default. For regular structs, you **must** access the fields directly, such as `my_struct.field` or use higher level APIs that are available on the struct if they exist, `Ecto.Changeset.get_field/2` for changesets
- Elixir's standard library has everything necessary for date and time manipulation. Familiarize yourself with the common `Time`, `Date`, `DateTime`, and `Calendar` interfaces by accessing their documentation as necessary. **Never** install additional dependencies unless asked or for date/time parsing (which you can use the `date_time_parser` package)
- Don't use `String.to_atom/1` on user input (memory leak risk)
- Predicate function names should not start with `is_` and should end in a question mark. Names like `is_thing` should be reserved for guards
- Elixir's builtin OTP primitives like `DynamicSupervisor` and `Registry`, require names in the child spec, such as `{DynamicSupervisor, name: MyApp.MyDynamicSup}`, then you can use `DynamicSupervisor.start_child(MyApp.MyDynamicSup, child_spec)`
- Use `Task.async_stream(collection, callback, options)` for concurrent enumeration with back-pressure. The majority of times you will want to pass `timeout: :infinity` as option

## Mix guidelines

- Read the docs and options before using tasks (by using `mix help task_name`)
- To debug test failures, run tests in a specific file with `mix test test/my_test.exs` or run all previously failed tests with `mix test --failed`
- `mix deps.clean --all` is **almost never needed**. **Avoid** using it unless you have good reason

## Test guidelines

- **Always use `start_supervised!/1`** to start processes in tests as it guarantees cleanup between tests
- **Avoid** `Process.sleep/1` and `Process.alive?/1` in tests
  - Instead of sleeping to wait for a process to finish, **always** use `Process.monitor/1` and assert on the DOWN message:

    ref = Process.monitor(pid)
    assert_receive {:DOWN, ^ref, :process, ^pid, :normal}

  - Instead of sleeping to synchronize before the next call, **always** use `_ = :sys.get_state/1` to ensure the process has handled prior messages

<!-- phoenix:elixir-end -->

<!-- phoenix:phoenix-start -->

## Phoenix guidelines

- Remember Phoenix router `scope` blocks include an optional alias which is prefixed for all routes within the scope. **Always** be mindful of this when creating routes within a scope to avoid duplicate module prefixes.

- You **never** need to create your own `alias` for route definitions! The `scope` provides the alias, ie:

      scope "/admin", AppWeb.Admin do
        pipe_through :browser

        live "/users", UserLive, :index
      end

  the UserLive route would point to the `AppWeb.Admin.UserLive` module

- `Phoenix.View` no longer is needed or included with Phoenix, don't use it

<!-- phoenix:phoenix-end -->

<!-- phoenix:ecto-start -->

## Ecto Guidelines

- **Always** preload Ecto associations in queries when they'll be accessed in templates, ie a message that needs to reference the `message.user.email`
- Remember `import Ecto.Query` and other supporting modules when you write `seeds.exs`
- `Ecto.Schema` fields always use the `:string` type, even for `:text`, columns, ie: `field :name, :string`
- `Ecto.Changeset.validate_number/2` **DOES NOT SUPPORT the `:allow_nil` option**. By default, Ecto validations only run if a change for the given field exists and the change value is not nil, so such as option is never needed
- You **must** use `Ecto.Changeset.get_field(changeset, :field)` to access changeset fields
- Fields which are set programmatically, such as `user_id`, must not be listed in `cast` calls or similar for security purposes. Instead they must be explicitly set when creating the struct
- **Always** invoke `mix ecto.gen.migration migration_name_using_underscores` when generating migration files, so the correct timestamp and conventions are applied

<!-- phoenix:ecto-end -->

<!-- phoenix:html-start -->

## Phoenix HTML guidelines

- Phoenix templates **always** use `~H` (known as HEEx), **never** use `~E`. In this project they are always inline sigils, never `.html.heex` files -- see the project guidelines above
- **Always** use the imported `Phoenix.Component.form/1` and `Phoenix.Component.inputs_for/1` function to build forms. **Never** use `Phoenix.HTML.form_for` or `Phoenix.HTML.inputs_for` as they are outdated
- When building forms **always** use the already imported `Phoenix.Component.to_form/2` (`assign(socket, form: to_form(...))` and `<.form for={@form} id="msg-form">`), then access those forms in the template via `@form[:field]`
- **Always** add unique DOM IDs to key elements (like forms, buttons, etc) when writing templates, these IDs can later be used in tests (`<.form for={@form} id="product-form">`)
- For "app wide" template imports, you can import/alias into the `my_app_web.ex`'s `html_helpers` block, so they will be available to all LiveViews, LiveComponent's, and all modules that do `use MyAppWeb, :html` (replace "my_app" by the actual app name)

- Elixir supports `if/else` but **does NOT support `if/else if` or `if/elsif`**. **Never use `else if` or `elseif` in Elixir**, **always** use `cond` or `case` for multiple conditionals.

  **Never do this (invalid)**:

      <%= if condition do %>
        ...
      <% else if other_condition %>
        ...
      <% end %>

  Instead **always** do this:

      <%= cond do %>
        <% condition -> %>
          ...
        <% condition2 -> %>
          ...
        <% true -> %>
          ...
      <% end %>

- HEEx require special tag annotation if you want to insert literal curly's like `{` or `}`. If you want to show a textual code snippet on the page in a `<pre>` or `<code>` block you _must_ annotate the parent tag with `phx-no-curly-interpolation`:

      <code phx-no-curly-interpolation>
        let obj = {key: "val"}
      </code>

  Within `phx-no-curly-interpolation` annotated tags, you can use `{` and `}` without escaping them, and dynamic Elixir expressions can still be used with `<%= ... %>` syntax

- HEEx class attrs support lists, but you must **always** use list `[...]` syntax. You can use the class list syntax to conditionally add classes, **always do this for multiple class values**:

      <a class={[
        "px-2 text-white",
        @some_flag && "py-5",
        if(@other_condition, do: "border-red-500", else: "border-blue-100"),
        ...
      ]}>Text</a>

  and **always** wrap `if`'s inside `{...}` expressions with parens, like done above (`if(@other_condition, do: "...", else: "...")`)

  and **never** do this, since it's invalid (note the missing `[` and `]`):

      <a class={
        "px-2 text-white",
        @some_flag && "py-5"
      }> ...
      => Raises compile syntax error on invalid HEEx attr syntax

- **Never** use `<% Enum.each %>` or non-for comprehensions for generating template content, instead **always** use `<%= for item <- @collection do %>`
- HEEx HTML comments use `<%!-- comment --%>`. **Always** use the HEEx HTML comment syntax for template comments (`<%!-- comment --%>`)
- HEEx allows interpolation via `{...}` and `<%= ... %>`, but the `<%= %>` **only** works within tag bodies. **Always** use the `{...}` syntax for interpolation within tag attributes, and for interpolation of values within tag bodies. **Always** interpolate block constructs (if, cond, case, for) within tag bodies using `<%= ... %>`.

  **Always** do this:

      <div id={@id}>
        {@my_assign}
        <%= if @some_block_condition do %>
          {@another_assign}
        <% end %>
      </div>

  and **Never** do this – the program will terminate with a syntax error:

      <%!-- THIS IS INVALID NEVER EVER DO THIS --%>
      <div id="<%= @invalid_interpolation %>">
        {if @invalid_block_construct do}
        {end}
      </div>

<!-- phoenix:html-end -->

<!-- phoenix:liveview-start -->

## Phoenix LiveView guidelines

- **Never** use the deprecated `live_redirect` and `live_patch` functions, instead **always** use the `<.link navigate={href}>` and `<.link patch={href}>` in templates, and `push_navigate` and `push_patch` functions LiveViews
- **Avoid LiveComponent's** unless you have a strong, specific need for them
- LiveViews should be named like `AppWeb.WeatherLive`, with a `Live` suffix. When you go to add LiveView routes to the router, the default `:browser` scope is **already aliased** with the `AppWeb` module, so you can just do `live "/weather", WeatherLive`

### LiveView streams

- **Always** use LiveView streams for collections for assigning regular lists to avoid memory ballooning and runtime termination with the following operations:
  - basic append of N items - `stream(socket, :messages, [new_msg])`
  - resetting stream with new items - `stream(socket, :messages, [new_msg], reset: true)` (e.g. for filtering items)
  - prepend to stream - `stream(socket, :messages, [new_msg], at: -1)`
  - deleting items - `stream_delete(socket, :messages, msg)`

- When using the `stream/3` interfaces in the LiveView, the LiveView template must 1) always set `phx-update="stream"` on the parent element, with a DOM id on the parent element like `id="messages"` and 2) consume the `@streams.stream_name` collection and use the id as the DOM id for each child. For a call like `stream(socket, :messages, [new_msg])` in the LiveView, the template would be:

      <div id="messages" phx-update="stream">
        <div :for={{id, msg} <- @streams.messages} id={id}>
          {msg.text}
        </div>
      </div>

- LiveView streams are _not_ enumerable, so you cannot use `Enum.filter/2` or `Enum.reject/2` on them. Instead, if you want to filter, prune, or refresh a list of items on the UI, you **must refetch the data and re-stream the entire stream collection, passing reset: true**:

      def handle_event("filter", %{"filter" => filter}, socket) do
        # re-fetch the messages based on the filter
        messages = list_messages(filter)

        {:noreply,
         socket
         |> assign(:messages_empty?, messages == [])
         # reset the stream with the new messages
         |> stream(:messages, messages, reset: true)}
      end

- LiveView streams _do not support counting or empty states_. If you need to display a count, you must track it using a separate assign. For empty states, you can use Tailwind classes:

      <div id="tasks" phx-update="stream">
        <div class="hidden only:block">No tasks yet</div>
        <div :for={{id, task} <- @streams.tasks} id={id}>
          {task.name}
        </div>
      </div>

  The above only works if the empty state is the only HTML block alongside the stream for-comprehension.

- When updating an assign that should change content inside any streamed item(s), you MUST re-stream the items
  along with the updated assign:

      def handle_event("edit_message", %{"message_id" => message_id}, socket) do
        message = Chat.get_message!(message_id)
        edit_form = to_form(Chat.change_message(message, %{content: message.content}))

        # re-insert message so @editing_message_id toggle logic takes effect for that stream item
        {:noreply,
         socket
         |> stream_insert(:messages, message)
         |> assign(:editing_message_id, String.to_integer(message_id))
         |> assign(:edit_form, edit_form)}
      end

  And in the template:

      <div id="messages" phx-update="stream">
        <div :for={{id, message} <- @streams.messages} id={id} class="flex group">
          {message.username}
          <%= if @editing_message_id == message.id do %>
            <%!-- Edit mode --%>
            <.form for={@edit_form} id="edit-form-#{message.id}" phx-submit="save_edit">
              ...
            </.form>
          <% end %>
        </div>
      </div>

- **Never** use the deprecated `phx-update="append"` or `phx-update="prepend"` for collections

### LiveView JavaScript interop

- Remember anytime you use `phx-hook="MyHook"` and that JS hook manages its own DOM, you **must** also set the `phx-update="ignore"` attribute
- **Always** provide an unique DOM id alongside `phx-hook` otherwise a compiler error will be raised

LiveView hooks come in two flavors, 1) colocated js hooks for "inline" scripts defined inside HEEx,
and 2) external `phx-hook` annotations where JavaScript object literals are defined and passed to the `LiveSocket` constructor.

#### Inline colocated js hooks

**Never** write raw embedded `<script>` tags in heex as they are incompatible with LiveView.
Instead, **always use a colocated js hook script tag (`:type={Phoenix.LiveView.ColocatedHook}`)
when writing scripts inside the template**:

    <input type="text" name="user[phone_number]" id="user-phone-number" phx-hook=".PhoneNumber" />
    <script :type={Phoenix.LiveView.ColocatedHook} name=".PhoneNumber">
      export default {
        mounted() {
          this.el.addEventListener("input", e => {
            let match = this.el.value.replace(/\D/g, "").match(/^(\d{3})(\d{3})(\d{4})$/)
            if(match) {
              this.el.value = `${match[1]}-${match[2]}-${match[3]}`
            }
          })
        }
      }
    </script>

- colocated hooks are automatically integrated into the app.js bundle
- colocated hooks names **MUST ALWAYS** start with a `.` prefix, i.e. `.PhoneNumber`

#### External phx-hook

External JS hooks (`<div id="myhook" phx-hook="MyHook">`) must be placed in `assets/js/` and passed to the
LiveSocket constructor:

    const MyHook = {
      mounted() { ... }
    }
    let liveSocket = new LiveSocket("/live", Socket, {
      hooks: { MyHook }
    });

#### Pushing events between client and server

Use LiveView's `push_event/3` when you need to push events/data to the client for a phx-hook to handle.
**Always** return or rebind the socket on `push_event/3` when pushing events:

    # re-bind socket so we maintain event state to be pushed
    socket = push_event(socket, "my_event", %{...})

    # or return the modified socket directly:
    def handle_event("some_event", _, socket) do
      {:noreply, push_event(socket, "my_event", %{...})}
    end

Pushed events can then be picked up in a JS hook with `this.handleEvent`:

    mounted() {
      this.handleEvent("my_event", data => console.log("from server:", data));
    }

Clients can also push an event to the server and receive a reply with `this.pushEvent`:

    mounted() {
      this.el.addEventListener("click", e => {
        this.pushEvent("my_event", { one: 1 }, reply => console.log("got reply from server:", reply));
      })
    }

Where the server handled it via:

    def handle_event("my_event", %{"one" => 1}, socket) do
      {:reply, %{two: 2}, socket}
    end

### LiveView tests

- `Phoenix.LiveViewTest` module and `LazyHTML` (included) for making your assertions
- Form tests are driven by `Phoenix.LiveViewTest`'s `render_submit/2` and `render_change/2` functions
- Come up with a step-by-step test plan that splits major test cases into small, isolated files. You may start with simpler tests that verify content exists, gradually add interaction tests
- **Always reference the key element IDs you added in the LiveView templates in your tests** for `Phoenix.LiveViewTest` functions like `element/2`, `has_element/2`, selectors, etc
- **Never** tests again raw HTML, **always** use `element/2`, `has_element/2`, and similar: `assert has_element?(view, "#my-form")`
- Instead of relying on testing text content, which can change, favor testing for the presence of key elements
- Focus on testing outcomes rather than implementation details
- Be aware that `Phoenix.Component` functions like `<.form>` might produce different HTML than expected. Test against the output HTML structure, not your mental model of what you expect it to be
- When facing test failures with element selectors, add debug statements to print the actual HTML, but use `LazyHTML` selectors to limit the output, ie:

      html = render(view)
      document = LazyHTML.from_fragment(html)
      matches = LazyHTML.filter(document, "your-complex-selector")
      IO.inspect(matches, label: "Matches")

### Form handling

#### Creating a form from params

If you want to create a form based on `handle_event` params:

    def handle_event("submitted", params, socket) do
      {:noreply, assign(socket, form: to_form(params))}
    end

When you pass a map to `to_form/1`, it assumes said map contains the form params, which are expected to have string keys.

You can also specify a name to nest the params:

    def handle_event("submitted", %{"user" => user_params}, socket) do
      {:noreply, assign(socket, form: to_form(user_params, as: :user))}
    end

#### Creating a form from changesets

When using changesets, the underlying data, form params, and errors are retrieved from it. The `:as` option is automatically computed too. E.g. if you have a user schema:

    defmodule MyApp.Users.User do
      use Ecto.Schema
      ...
    end

And then you create a changeset that you pass to `to_form`:

    %MyApp.Users.User{}
    |> Ecto.Changeset.change()
    |> to_form()

Once the form is submitted, the params will be available under `%{"user" => user_params}`.

In the template, the form form assign can be passed to the `<.form>` function component:

    <.form for={@form} id="todo-form" phx-change="validate" phx-submit="save">
      <.input field={@form[:field]} type="text" />
    </.form>

Always give the form an explicit, unique DOM ID, like `id="todo-form"`.

#### Avoiding form errors

**Always** use a form assigned via `to_form/2` in the LiveView, and the `<.input>` component in the template. In the template **always access forms this**:

    <%!-- ALWAYS do this (valid) --%>
    <.form for={@form} id="my-form">
      <.input field={@form[:field]} type="text" />
    </.form>

And **never** do this:

    <%!-- NEVER do this (invalid) --%>
    <.form for={@changeset} id="my-form">
      <.input field={@changeset[:field]} type="text" />
    </.form>

- You are FORBIDDEN from accessing the changeset in the template as it will cause errors
- **Never** use `<.form let={f} ...>` in the template, instead **always use `<.form for={@form} ...>`**, then drive all form references from the form assign as in `@form[:field]`. The UI should **always** be driven by a `to_form/2` assigned in the LiveView module that is derived from a changeset

<!-- phoenix:liveview-end -->

<!-- usage-rules-end -->
