defmodule Yabet.Release do
  @moduledoc """
  Tasks that have to run inside a release, where Mix is not available.

  `mix ecto.migrate` cannot be used in a release, so migrations go through
  `Ecto.Migrator` directly. Called by `bin/migrate`, which `make deploy-start`
  runs before booting the server.
  """

  @app :yabet

  @doc "Runs every pending migration for each configured repo."
  def migrate do
    load_app()

    for repo <- repos() do
      {:ok, _fun_return, _apps} =
        Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, :up, all: true))
    end
  end

  @doc "Rolls `repo` back to `version`."
  def rollback(repo, version) do
    load_app()

    {:ok, _fun_return, _apps} =
      Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, :down, to: version))
  end

  @doc """
  Brings the item list up to date with the OSRS Wiki. What `make import-items` runs.

  Unlike the others this one is called over `rpc`, inside the running app.
  """
  def import_items do
    case Yabet.Osrs.Items.Import.run() do
      {:ok, result} -> IO.puts(Yabet.Osrs.Items.Report.render(result))
      {:error, reason} -> IO.puts("Item import failed, nothing was written: #{inspect(reason)}")
    end
  end

  defp repos do
    Application.fetch_env!(@app, :ecto_repos)
  end

  # Loads the app without starting it: migrations must run before the
  # supervision tree (and Oban with it) comes up.
  defp load_app do
    Application.load(@app)
  end
end
