defmodule YabetWeb.InvitationController do
  @moduledoc """
  Redeeming an invitation, which is the only way an admin account is created.

  The token travels in the URL, so it is treated as the credential it is: the page
  is rendered only if the token is currently redeemable, and the form posts back to
  the same token rather than carrying it in a hidden field.
  """

  use YabetWeb, :controller

  alias Yabet.Accounts
  alias YabetWeb.AdminAuth

  def new(conn, %{"token" => token}) do
    case Accounts.invitation_by_token(token, authorize?: false) do
      {:ok, %{accepted_at: nil} = invitation} ->
        if expired?(invitation) do
          render_unusable(conn, dgettext("auth", "That invitation has expired."))
        else
          render_form(conn, token, nil, "")
        end

      _unusable ->
        render_unusable(
          conn,
          dgettext("auth", "That invitation link is not valid any more.")
        )
    end
  end

  def create(conn, %{"token" => token, "admin" => params}) do
    attrs = %{
      username: params["username"] || "",
      invitation_token: token,
      password: params["password"] || "",
      password_confirmation: params["password_confirmation"] || ""
    }

    case Accounts.accept_invitation(attrs, authorize?: false) do
      {:ok, _user} ->
        # Sign in with the credentials just chosen rather than with the record that
        # came back. Creating a user does not mint a session token -- only the
        # sign-in strategy does -- and the session stores the token, not the id.
        {:ok, signed_in} = Accounts.sign_in(attrs.username, attrs.password)

        conn
        |> put_flash(:info, dgettext("auth", "Welcome. Your admin account is ready."))
        |> AdminAuth.sign_in(signed_in)

      {:error, error} ->
        conn
        |> put_status(:unprocessable_entity)
        |> render_form(token, error, attrs.username)
    end
  end

  defp render_form(conn, token, error, username) do
    render(conn, :new,
      page_title: dgettext("auth", "Accept your invitation"),
      token: token,
      error: error && error_message(error),
      username: username
    )
  end

  defp render_unusable(conn, message) do
    conn
    |> put_status(:not_found)
    |> render(:unusable, page_title: dgettext("auth", "Invitation"), message: message)
  end

  defp expired?(invitation) do
    DateTime.compare(invitation.expires_at, DateTime.utc_now()) != :gt
  end

  # Ash errors carry a field and a message per problem; the form has no per-field
  # slots to hang them on, so they are joined into one line.
  defp error_message(%Ash.Error.Invalid{errors: errors}) do
    errors
    |> Enum.map(&describe/1)
    |> Enum.uniq()
    |> Enum.join(" ")
  end

  defp error_message(_other), do: dgettext("auth", "That did not work. Check the form and retry.")

  defp describe(%{field: field, message: message} = error) when not is_nil(field) do
    "#{humanize_field(field)} #{interpolate(message, error)}."
  end

  defp describe(%{message: message} = error) when is_binary(message) do
    interpolate(message, error) <> "."
  end

  defp describe(_error), do: dgettext("auth", "Something was wrong with that.")

  # Ash keeps placeholders and their values apart, so a message arrives as
  # "length must be greater than or equal to %{min}" with `min` sitting in `vars`.
  # Rendered as-is, the page shows the placeholder.
  #
  # Only scalars are substituted. `vars` is shaped by whoever raised the error and
  # is not always the flat keyword list it looks like, so anything that would not
  # convert cleanly is left alone rather than crashing the page it was supposed to
  # explain.
  defp interpolate(message, error) when is_binary(message) do
    error
    |> Map.get(:vars, [])
    |> List.wrap()
    |> Enum.reduce(message, fn
      {key, value}, acc when is_binary(value) or is_number(value) or is_atom(value) ->
        String.replace(acc, "%{#{key}}", to_string(value))

      _unsubstitutable, acc ->
        acc
    end)
  end

  defp interpolate(_message, _error), do: dgettext("auth", "was not accepted")

  defp humanize_field(:username), do: dgettext("auth", "Username")
  defp humanize_field(:password), do: dgettext("auth", "Password")
  defp humanize_field(:password_confirmation), do: dgettext("auth", "Password confirmation")
  defp humanize_field(:invitation_token), do: dgettext("auth", "That invitation")
  defp humanize_field(other), do: to_string(other)
end
