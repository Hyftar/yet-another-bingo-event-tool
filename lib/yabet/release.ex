defmodule Yabet.Release do
  @moduledoc """
  Tasks that have to run inside a release, where Mix is not available.

  `mix ecto.migrate` cannot be used in a release, so migrations go through
  `Ecto.Migrator` directly. Called by `bin/migrate`, which the container runs
  before booting the server.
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

  @doc """
  Creates the first admin, from `ADMIN_USERNAME` and `ADMIN_PASSWORD`. What
  `make create-admin` runs.

  The seeds are for development: their `admin`/`admin` is published, and this app is
  not. Like them it only works while there are no accounts; everybody after the first
  is invited.
  """
  def create_admin do
    load_app()
    {:ok, _apps} = Application.ensure_all_started(:bcrypt_elixir)

    username = System.fetch_env!("ADMIN_USERNAME")
    password = System.fetch_env!("ADMIN_PASSWORD")

    {:ok, message, _apps} =
      Ecto.Migrator.with_repo(Yabet.Repo, fn _repo -> create_admin(username, password) end)

    IO.puts(message)
  end

  # `:bootstrap_admin` takes any password, for the sake of the seeds.
  defp create_admin(username, password) do
    cond do
      Yabet.Accounts.admin_count() > 0 ->
        "Not created: there is an admin already, who can invite others from /app/admins."

      String.length(password) < 8 ->
        "Not created: the password must be at least 8 characters."

      true ->
        attrs = %{username: username, password: password}

        case Yabet.Accounts.bootstrap_admin(attrs, authorize?: false) do
          {:ok, admin} -> "Created #{admin.username}. Sign in at /log-in."
          {:error, error} -> "Not created: #{Exception.message(error)}"
        end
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
