defmodule Yabet.Bingo.Validations.Snowflake do
  @moduledoc """
  Refuses a changed value that cannot be a Discord ID.

  A snowflake is an unsigned 64-bit number whose high bits are a timestamp, which
  makes every one in use 17 to 20 digits long. That catches a pasted name, link or
  mention; whether the server or channel exists is only known to Discord.
  """

  use Ash.Resource.Validation

  @largest 0xFFFFFFFFFFFFFFFF

  @impl Ash.Resource.Validation
  def init(opts) do
    if is_atom(opts[:attribute]) and not is_nil(opts[:attribute]) do
      {:ok, opts}
    else
      {:error, "expected :attribute to be the name of an attribute"}
    end
  end

  @impl Ash.Resource.Validation
  def validate(changeset, opts, _context) do
    attribute = opts[:attribute]

    case changeset.attributes do
      %{^attribute => value} when is_binary(value) -> check(attribute, value)
      _unchanged_or_cleared -> :ok
    end
  end

  # The new value is always at hand, so there is nothing to ask the database.
  @impl Ash.Resource.Validation
  def atomic(changeset, opts, context), do: validate(changeset, opts, context)

  defp check(attribute, value) do
    if value =~ ~r/\A[0-9]{17,20}\z/ and String.to_integer(value) <= @largest do
      :ok
    else
      {:error, field: attribute, message: "must be a Discord ID: 17 to 20 digits, nothing else"}
    end
  end
end
