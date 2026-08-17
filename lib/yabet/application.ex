defmodule Yabet.Application do
  @moduledoc false

  use Application

  @impl Application
  def start(_type, _args) do
    children = [
      Yabet.Repo,
      {Oban, Application.fetch_env!(:yabet, Oban)}
    ]

    Supervisor.start_link(children, strategy: :one_for_one, name: Yabet.Supervisor)
  end
end
