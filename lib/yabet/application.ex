defmodule Yabet.Application do
  @moduledoc false

  use Application

  @impl Application
  def start(_type, _args) do
    children = [
      YabetWeb.Telemetry,
      Yabet.Repo,
      {DNSCluster, query: Application.get_env(:yabet, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: Yabet.PubSub},
      {Oban, Application.fetch_env!(:yabet, Oban)},
      # Start serving requests last, so nothing can hit the web layer before the
      # repo and the job queue are up.
      YabetWeb.Endpoint
    ]

    Supervisor.start_link(children, strategy: :one_for_one, name: Yabet.Supervisor)
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl Application
  def config_change(changed, _new, removed) do
    YabetWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
