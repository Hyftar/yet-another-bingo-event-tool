defmodule Mix.Tasks.Yabet.ImportItems do
  @shortdoc "Imports or refreshes OSRS items from the OSRS Wiki"

  @moduledoc """
  Runs `Yabet.Osrs.Items.Import.run/1`.

  Needed once before a board can be built, and again whenever a game update adds
  items worth putting on one. Safe to re-run: only new and changed items are
  written.

      direnv exec . mix yabet.import_items

  Starts the database connection and nothing else. Starting the whole application
  would connect the Discord bot wherever a token is configured, and re-register
  the server's slash commands from whatever is checked out.

  On a deployed release, where there is no Mix, use `make import-items`.
  """

  use Mix.Task

  @requirements ["app.config"]

  @impl Mix.Task
  def run(_args) do
    {:ok, _apps} = Application.ensure_all_started(:req)

    {:ok, result, _apps} =
      Ecto.Migrator.with_repo(Yabet.Repo, fn _repo -> Yabet.Osrs.Items.Import.run() end)

    case result do
      {:ok, result} -> Mix.shell().info(Yabet.Osrs.Items.Report.render(result))
      {:error, reason} -> Mix.raise("Item import failed, nothing was written: #{inspect(reason)}")
    end
  end
end
