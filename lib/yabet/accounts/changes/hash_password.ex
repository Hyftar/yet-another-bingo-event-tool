defmodule Yabet.Accounts.Changes.HashPassword do
  @moduledoc """
  Validates the `password`/`password_confirmation` pair and writes the bcrypt hash.

  Hand-rolled rather than reused from the password strategy because that
  strategy's own hashing change is wired to its register and reset actions, and
  both are switched off here: registration is invite-only and there is no reset
  without email. This runs on `:accept_invitation` and `:change_password` instead.

  Uses the same `AshAuthentication.BcryptProvider` the strategy verifies against,
  so a hash written here is one sign-in can check.
  """

  use Ash.Resource.Change

  @min_length 8

  @doc """
  Options:

    * `:min_length` - shortest password accepted. Defaults to 8. Only
      `:bootstrap_admin` overrides it, to allow the published seed credential.

  """
  @impl Ash.Resource.Change
  def change(changeset, opts, _context) do
    min_length = Keyword.get(opts, :min_length, @min_length)
    password = Ash.Changeset.get_argument(changeset, :password)
    confirmation = Ash.Changeset.get_argument(changeset, :password_confirmation)

    changeset
    |> validate_length(password, min_length)
    |> validate_confirmation(password, confirmation)
    |> hash(password)
  end

  defp validate_length(changeset, password, min_length) when is_binary(password) do
    if String.length(password) < min_length do
      # The count goes straight into the message rather than into `vars`. Passing
      # `vars:` through the keyword form of `add_error/2` nests it a level deeper
      # than anything reads it back out at, which turns the placeholder into a
      # crash the moment something tries to render it.
      Ash.Changeset.add_error(changeset,
        field: :password,
        message: "must be at least #{min_length} characters"
      )
    else
      changeset
    end
  end

  defp validate_length(changeset, _not_a_string, _min_length), do: changeset

  defp validate_confirmation(changeset, password, confirmation) when password != confirmation do
    Ash.Changeset.add_error(changeset,
      field: :password_confirmation,
      message: "does not match the password"
    )
  end

  defp validate_confirmation(changeset, _password, _confirmation), do: changeset

  # Only hash once the changeset is otherwise clean. Bcrypt is deliberately slow,
  # and there is no reason to spend that on a request that is already rejected.
  defp hash(%{valid?: false} = changeset, _password), do: changeset

  defp hash(changeset, password) when is_binary(password) do
    case AshAuthentication.BcryptProvider.hash(password) do
      {:ok, hashed} ->
        Ash.Changeset.force_change_attribute(changeset, :hashed_password, hashed)

      :error ->
        Ash.Changeset.add_error(changeset, field: :password, message: "could not be hashed")
    end
  end

  defp hash(changeset, _not_a_string), do: changeset
end
