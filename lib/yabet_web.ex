defmodule YabetWeb do
  @moduledoc """
  The entrypoint for defining your web interface, such
  as controllers, components, channels, and so on.

  This can be used in your application as:

      use YabetWeb, :controller
      use YabetWeb, :html

  The definitions below will be executed for every controller,
  component, etc, so keep them short and clean, focused
  on imports, uses and aliases.

  Do NOT define functions inside the quoted expressions
  below. Instead, define additional modules and import
  those modules here.
  """

  def static_paths, do: ~w(assets fonts images favicon.ico robots.txt)

  def router do
    quote do
      use Phoenix.Router, helpers: false

      # Import common connection and controller functions to use in pipelines
      import Plug.Conn
      import Phoenix.Controller
      import Phoenix.LiveView.Router
    end
  end

  def channel do
    quote do
      use Phoenix.Channel
    end
  end

  def controller do
    quote do
      use Phoenix.Controller, formats: [:html, :json]

      use Gettext, backend: YabetWeb.Gettext

      import Plug.Conn

      unquote(verified_routes())
    end
  end

  def live_view do
    quote do
      use Phoenix.LiveView

      unquote(html_helpers())
    end
  end

  def live_component do
    quote do
      use Phoenix.LiveComponent

      unquote(html_helpers())
    end
  end

  def html do
    quote do
      use Phoenix.Component

      # Import convenience functions from controllers
      import Phoenix.Controller,
        only: [get_csrf_token: 0, view_module: 1, view_template: 1]

      # Include general helpers for rendering HTML
      unquote(html_helpers())
    end
  end

  defp html_helpers do
    quote do
      # Translation
      use Gettext, backend: YabetWeb.Gettext

      # HTML escaping functionality
      import Phoenix.HTML
      # Core UI components
      import YabetWeb.CoreComponents
      import YabetWeb.DatetimeInput
      # Components specific to bingo events, a module each
      import YabetWeb.BingoComponents.BalanceForm
      import YabetWeb.BingoComponents.BoardGrid
      import YabetWeb.BingoComponents.BoardPanel
      import YabetWeb.BingoComponents.EmptyState
      import YabetWeb.BingoComponents.EventCard
      import YabetWeb.BingoComponents.BoardUpdateFields
      import YabetWeb.BingoComponents.CompetitionFields
      import YabetWeb.BingoComponents.CompetitionPanel
      import YabetWeb.BingoComponents.CompetitionProblem
      import YabetWeb.BingoComponents.CopyLink
      import YabetWeb.BingoComponents.EventFields
      import YabetWeb.BingoComponents.GoalProgress
      import YabetWeb.BingoComponents.GpAmount
      import YabetWeb.BingoComponents.ItemImage
      import YabetWeb.BingoComponents.ItemName
      import YabetWeb.BingoComponents.ItemTags
      import YabetWeb.BingoComponents.LayoutToolbar
      import YabetWeb.BingoComponents.Measure
      import YabetWeb.BingoComponents.NotBuiltYet
      import YabetWeb.BingoComponents.Pager
      import YabetWeb.BingoComponents.PlayerAccount
      import YabetWeb.BingoComponents.PlayerDetails
      import YabetWeb.BingoComponents.PlayerList
      import YabetWeb.BingoComponents.RequirementNode
      import YabetWeb.BingoComponents.ScheduleFields
      import YabetWeb.BingoComponents.SecretCodeInput
      import YabetWeb.BingoComponents.SlimBoard
      import YabetWeb.BingoComponents.StatusBadge
      import YabetWeb.BingoComponents.SummaryTile
      import YabetWeb.BingoComponents.TeamComparison
      import YabetWeb.BingoComponents.TeamSettingsForm
      import YabetWeb.BingoComponents.TeamTabs
      import YabetWeb.BingoComponents.TeamsPanel
      import YabetWeb.BingoComponents.TilePanel
      # Display formatting for DateTimes
      import Yabet.Utils.DateTime

      unquote(utils())

      # Common modules used in templates
      alias Phoenix.LiveView.JS
      alias YabetWeb.Layouts

      # Routes generation with the ~p sigil
      unquote(verified_routes())
    end
  end

  def verified_routes do
    quote do
      use Phoenix.VerifiedRoutes,
        endpoint: YabetWeb.Endpoint,
        router: YabetWeb.Router,
        statics: YabetWeb.static_paths()
    end
  end

  def utils do
    quote do
      import Yabet.Utils.Wrap
      import Yabet.Utils.Env
    end
  end

  @doc """
  When used, dispatch to the appropriate controller/live_view/etc.
  """
  defmacro __using__(which) when is_atom(which) do
    apply(__MODULE__, which, [])
  end
end
