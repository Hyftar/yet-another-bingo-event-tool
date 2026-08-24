defmodule YabetWeb.Router do
  use YabetWeb, :router

  import YabetWeb.AdminAuth

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {YabetWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
    plug :fetch_current_admin
  end

  pipeline :api do
    plug :accepts, ["json"]
  end

  # Public side: the landing page explaining how events work, plus sign-in.
  scope "/", YabetWeb do
    pipe_through :browser

    get "/", PageController, :home
    get "/log-in", SessionController, :new
    delete "/log-out", SessionController, :delete
  end

  # Admin side. Everything here needs an account; there is no player-facing UI
  # because players interact with events entirely through Discord.
  scope "/app", YabetWeb do
    pipe_through [:browser, :require_admin]

    live_session :admin, on_mount: [{YabetWeb.AdminAuth, :require_admin}] do
      live "/", DashboardLive, :index
      live "/submissions", SubmissionReviewLive, :index
      live "/events/:id", EventLive.Show, :show
    end
  end

  # TODO: the Discord bot needs an API surface here -- registering a player for an
  # event, posting a submission, reading board state. Authenticate it with a
  # shared token or a machine account rather than the browser session pipeline.
  #
  #     scope "/api", YabetWeb.Api do
  #       pipe_through :api
  #     end

  # Enable LiveDashboard in development
  if Application.compile_env(:yabet, :dev_routes) do
    # If you want to use the LiveDashboard in production, you should put
    # it behind authentication and allow only admins to access it.
    import Phoenix.LiveDashboard.Router

    scope "/dev" do
      pipe_through :browser

      live_dashboard "/dashboard", metrics: YabetWeb.Telemetry
    end
  end
end
