defmodule Yabet.Application do
  @moduledoc false

  use Application

  @impl Application
  def start(_type, _args) do
    # The Discord bot, but only when a token is configured. See `Yabet.Discord`
    # for why nostrum is not started by OTP the usual way.
    children =
      [
        YabetWeb.Telemetry,
        Yabet.Repo,
        Yabet.Vault,
        {DNSCluster, query: Application.get_env(:yabet, :dns_cluster_query) || :ignore},
        {Phoenix.PubSub, name: Yabet.PubSub},
        {Oban, Application.fetch_env!(:yabet, Oban)}
      ] ++
        Yabet.Discord.children() ++
        [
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
