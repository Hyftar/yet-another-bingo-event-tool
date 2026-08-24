defmodule Yabet.Accounts.Validations.CurrentPassword do
  @moduledoc """
  Requires the account's existing password before it can be changed.

  Stops a hijacked session from locking the real owner out of their own account.
  """

  use Ash.Resource.Validation

  @impl Ash.Resource.Validation
  def validate(changeset, _opts, _context) do
    current = Ash.Changeset.get_argument(changeset, :current_password)
    hashed = Ash.Changeset.get_data(changeset, :hashed_password)

    if is_binary(current) and is_binary(hashed) and
         AshAuthentication.BcryptProvider.valid?(current, hashed) do
      :ok
    else
      {:error, field: :current_password, message: "is not correct"}
    end
  end
end
