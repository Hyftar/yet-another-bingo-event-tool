defmodule Yabet.Secrets do
  @moduledoc """
  Supplies the secrets `AshAuthentication` asks for at runtime.

  Read from application config rather than baked in at compile time, so a release
  picks up the real value from the environment. See `config/runtime.exs`.
  """

  use AshAuthentication.Secret

  @impl AshAuthentication.Secret
  def secret_for(
        [:authentication, :tokens, :signing_secret],
        Yabet.Accounts.User,
        _opts,
        _context
      ) do
    Application.fetch_env(:yabet, :token_signing_secret)
  end
end
