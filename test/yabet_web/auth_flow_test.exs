defmodule YabetWeb.AuthFlowTest do
  use YabetWeb.ConnCase, async: true

  alias Yabet.Accounts

  import Phoenix.LiveViewTest
  import Yabet.AccountsFixtures

  describe "the admin routes are gated" do
    test "signed out, /app sends you to sign in", %{conn: conn} do
      conn = get(conn, ~p"/app")

      assert redirected_to(conn) == ~p"/log-in"
      assert Phoenix.Flash.get(conn.assigns.flash, :error) =~ "sign in"
    end

    test "every admin route is gated, not just the dashboard", %{conn: conn} do
      for path <- [~p"/app", ~p"/app/submissions", ~p"/app/admins", ~p"/app/dashboard"] do
        assert redirected_to(get(conn, path)) == ~p"/log-in"
      end
    end

    test "signed in, /app renders", %{conn: conn} do
      admin = bootstrap_admin()

      conn = conn |> sign_in(admin) |> get(~p"/app")

      assert html_response(conn, 200) =~ "Dashboard"
    end

    test "the LiveView socket is gated too, not only the request", %{conn: conn} do
      # Without the on_mount hook an admin deleted mid-session would keep working
      # until they did a full page load.
      assert {:error, {:redirect, %{to: "/log-in"}}} =
               conn |> Plug.Test.init_test_session(%{}) |> live(~p"/app")
    end
  end

  describe "there is no register page" do
    test "/register and /sign-up are not routes", %{conn: _conn} do
      # The app is invite-only, and `Yabet.Accounts.User` has no register action,
      # so there is nothing for such a page to call. Asserted against the route
      # table rather than a request, so it tests the claim and not how Phoenix
      # happens to report a miss.
      for path <- ["/register", "/sign-up", "/signup", "/app/register"] do
        assert Phoenix.Router.route_info(YabetWeb.Router, "GET", path, "example.com") == :error
        assert Phoenix.Router.route_info(YabetWeb.Router, "POST", path, "example.com") == :error
      end
    end
  end

  describe "signing in over HTTP" do
    test "the form is reachable while signed out", %{conn: conn} do
      body = conn |> get(~p"/log-in") |> html_response(200)

      assert body =~ "Sign in"
      assert body =~ "Username"
      # No mention of email anywhere: the app cannot send any.
      refute body =~ "mail"
    end

    test "right credentials land you on the dashboard", %{conn: conn} do
      bootstrap_admin()

      conn =
        post(conn, ~p"/log-in", %{
          "admin" => %{"username" => "root", "password" => valid_password()}
        })

      assert redirected_to(conn) == ~p"/app"
      assert get_session(conn, "user_token")
    end

    test "wrong credentials re-render with one vague message", %{conn: conn} do
      bootstrap_admin()

      conn = post(conn, ~p"/log-in", %{"admin" => %{"username" => "root", "password" => "wrong"}})
      body = html_response(conn, 401)

      # Deliberately the same wording as an unknown username, so the form does not
      # reveal which usernames exist.
      assert body =~ "do not match an account"
      refute get_session(conn, "user_token")
    end

    test "an unknown username says exactly the same thing", %{conn: conn} do
      bootstrap_admin()

      conn =
        post(conn, ~p"/log-in", %{"admin" => %{"username" => "ghost", "password" => "wrong"}})

      assert html_response(conn, 401) =~ "do not match an account"
    end

    test "already signed in, the form redirects away", %{conn: conn} do
      admin = bootstrap_admin()

      conn = conn |> sign_in(admin) |> get(~p"/log-in")

      assert redirected_to(conn) == ~p"/app"
    end

    test "signing out ends the session", %{conn: conn} do
      admin = bootstrap_admin()

      conn = conn |> sign_in(admin) |> delete(~p"/log-out")
      assert redirected_to(conn) == ~p"/"

      # `configure_session(drop: true)` takes effect in `before_send`, so the
      # in-memory session still reads as populated here. What matters is the next
      # request, which is where the dropped cookie shows up.
      assert conn |> recycle() |> get(~p"/app") |> redirected_to() == ~p"/log-in"
    end

    test "signing out revokes the token, so a captured copy is dead", %{conn: conn} do
      admin = bootstrap_admin()

      # Take the same token the session will hold, so it can be checked afterwards.
      conn = sign_in(conn, admin)
      token = get_session(conn, "user_token")
      refute AshAuthentication.TokenResource.Actions.token_revoked?(Yabet.Accounts.Token, token)

      delete(conn, ~p"/log-out")

      # Dropping the cookie only protects the browser in front of you; revoking is
      # what kills a copy taken from a shared machine.
      assert AshAuthentication.TokenResource.Actions.token_revoked?(Yabet.Accounts.Token, token)
    end
  end

  describe "redeeming an invitation over HTTP" do
    setup do
      %{admin: bootstrap_admin()}
    end

    test "the form is reachable from a live token", %{conn: conn, admin: admin} do
      {_invitation, token} = invitation(admin)

      body = conn |> get(~p"/invite/#{token}") |> html_response(200)

      assert body =~ "Accept your invitation"
      assert body =~ "Confirm password"
    end

    test "a made-up token gets a dead end, not a form", %{conn: conn} do
      body = conn |> get(~p"/invite/nonsense") |> html_response(404)

      assert body =~ "not valid any more"
      refute body =~ "Confirm password"
    end

    test "a spent token gets the same dead end", %{conn: conn, admin: admin} do
      {_invitation, token} = invitation(admin)

      Accounts.accept_invitation!(
        %{
          username: "first",
          invitation_token: token,
          password: valid_password(),
          password_confirmation: valid_password()
        },
        authorize?: false
      )

      # Same wording as a token that never existed: whether it was once real is
      # not information the visitor needs.
      assert conn |> get(~p"/invite/#{token}") |> html_response(404) =~ "not valid any more"
    end

    test "submitting creates the account and signs them straight in", %{conn: conn, admin: admin} do
      {_invitation, token} = invitation(admin)

      conn =
        post(conn, ~p"/invite/#{token}", %{
          "admin" => %{
            "username" => "newcomer",
            "password" => "a long enough password",
            "password_confirmation" => "a long enough password"
          }
        })

      assert redirected_to(conn) == ~p"/app"
      assert get_session(conn, "user_token")
      assert {:ok, _} = Accounts.sign_in("newcomer", "a long enough password")
    end

    test "a bad submission re-renders with the reason", %{conn: conn, admin: admin} do
      {_invitation, token} = invitation(admin)

      conn =
        post(conn, ~p"/invite/#{token}", %{
          "admin" => %{
            "username" => "newcomer",
            "password" => "short",
            "password_confirmation" => "short"
          }
        })

      body = html_response(conn, 422)
      assert body =~ "8 characters"
      # And the link still works, so a typo does not burn the invitation.
      assert conn |> recycle() |> get(~p"/invite/#{token}") |> html_response(200) =~
               "Accept your invitation"
    end
  end

  describe "the admins page" do
    test "lists admins and marks which one is you", %{conn: conn} do
      admin = bootstrap_admin()

      {:ok, _live, html} = conn |> sign_in(admin) |> live(~p"/app/admins")

      assert html =~ "root"
      assert html =~ "you"
    end

    test "inviting shows the link exactly once", %{conn: conn} do
      admin = bootstrap_admin()
      {:ok, live, _html} = conn |> sign_in(admin) |> live(~p"/app/admins")

      html = live |> element("form[phx-submit=invite]") |> render_submit(%{"note" => "for Simon"})

      assert html =~ "shown only once"
      assert has_element?(live, "#invite-link-copy")

      # The whole link, ready to be opened by somebody who is not signed in.
      [url] =
        html
        |> LazyHTML.from_fragment()
        |> LazyHTML.query("#invite-link-url")
        |> LazyHTML.attribute("value")

      assert build_conn() |> get(URI.parse(url).path) |> html_response(200)

      # Dismissing it is the end of it: the token is stored hashed, so nothing can
      # display it again.
      html = live |> element("button[phx-click=dismiss-invite]") |> render_click()
      refute html =~ "shown only once"
    end

    test "a pending invitation can be revoked", %{conn: conn} do
      admin = bootstrap_admin()
      {invitation, _token} = invitation(admin, %{note: "regrettable"})

      {:ok, live, html} = conn |> sign_in(admin) |> live(~p"/app/admins")
      assert html =~ "regrettable"

      html = live |> element(~s{button[phx-value-id="#{invitation.id}"]}) |> render_click()

      assert html =~ "Invitation revoked"
      refute html =~ "regrettable"
    end

    test "the only admin cannot delete themselves from the UI", %{conn: conn} do
      admin = bootstrap_admin()

      {:ok, _live, html} = conn |> sign_in(admin) |> live(~p"/app/admins")

      assert html =~ "You are the only admin"
      assert html =~ "disabled"
    end

    test "with a second admin, deletion is offered and works", %{conn: conn} do
      root = bootstrap_admin()
      other = invited_admin(root)

      {:ok, live, html} = conn |> sign_in(other) |> live(~p"/app/admins")
      refute html =~ "You are the only admin"

      live |> element("button[phx-click=confirm-delete]") |> render_click()
      live |> element("button[phx-click=delete-account]") |> render_click()

      assert_redirect(live, ~p"/log-out?_method=delete")
      assert Accounts.admin_count() == 1
    end
  end
end
