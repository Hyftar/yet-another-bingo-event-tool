defmodule YabetWeb.Router do
  use YabetWeb, :router
  use AshAuthentication.Phoenix.Router

  import Phoenix.LiveDashboard.Router
  import YabetWeb.AdminAuth

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {YabetWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
    # Verifies the session token and assigns `:current_user`, or leaves it nil.
    plug :load_from_session
  end

  pipeline :api do
    plug :accepts, ["json"]
  end

  # The container health check, which is what gates a `start-first` swarm
  # update. No pipeline: it must not depend on a session, a layout or CSRF, and
  # nothing about it is browser-facing. `log: false` because it is polled every
  # few seconds and would otherwise bury the real request log.
  scope "/", YabetWeb do
    get "/health", HealthController, :show, log: false
  end

  # Item icons, for the public board as much as for admins. No pipeline: without a
  # session there is no cookie, and anything in between may cache them.
  scope "/", YabetWeb do
    get "/item-images/:file_name", ItemImageController, :show
  end

  # Public side: the landing page and the boards.
  scope "/", YabetWeb do
    pipe_through :browser

    get "/", PageController, :home
    delete "/log-out", SessionController, :delete

    # For anybody with the link, signed in or not.
    live_session :public, on_mount: {YabetWeb.BrowserTimezone, :assign_timezone} do
      live "/boards/:id", PublicBoardLive, :show
    end
  end

  # Reachable only while signed out. There is no register route: the app is
  # invite-only, and `Yabet.Accounts.User` has no action that would serve one.
  scope "/", YabetWeb do
    pipe_through [:browser, :redirect_if_signed_in]

    get "/log-in", SessionController, :new
    post "/log-in", SessionController, :create
    get "/invite/:token", InvitationController, :new
    post "/invite/:token", InvitationController, :create
  end

  # Admin side. Everything here needs an account. All that players get to see is the
  # public board above; the rest they do through Discord.
  scope "/app", YabetWeb do
    pipe_through [:browser, :require_admin]

    ash_authentication_live_session :admin,
      on_mount: [
        {YabetWeb.AdminAuth, :require_admin},
        {YabetWeb.BrowserTimezone, :assign_timezone}
      ] do
      live "/", DashboardLive, :index
      live "/submissions", SubmissionReviewLive, :index
      live "/events/new", EventLive.New, :new
      live "/events/:id", EventLive.Show, :show
      live "/events/:event_id/tiles/:id", TileLive, :show
      live "/players", PlayerLive, :index
      live "/items", ItemLive, :index
      live "/admins", AdminLive, :index
    end

    get "/submissions/:id/screenshot", ScreenshotController, :show

    # `live_dashboard` opens a `live_session` of its own with a hardcoded `session`
    # MFA, so the auth token cannot be threaded into it and there is no `on_mount`
    # equivalent of `:require_admin` available here.
    #
    # The `:require_admin` plug above is what protects it, and that is enough for
    # the initial mount: `live_session` hands out a server-signed session, and only
    # a request that got through the pipeline ever receives one. What is missing is
    # the re-check on reconnect, so an admin deleted mid-session keeps this page
    # until they reload.
    live_dashboard "/dashboard", metrics: YabetWeb.Telemetry
  end
end
