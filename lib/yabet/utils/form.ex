defmodule Yabet.Utils.Form do
  @doc """
  Whether a form value is missing, as `nil` or as the empty string a cleared
  input sends.

  A macro so it can be used in a guard, and the body has to stay quoted. Without
  the quote, `value` is the caller's AST rather than their value, `in` is
  evaluated against that AST while the macro expands, and every call that is not
  a literal expands to `false`.
  """
  defmacro blank?(value) do
    quote do: unquote(value) in [nil, ""]
  end

  def blank_to_nil(value) when is_binary(value) do
    case String.trim(value) do
      "" -> nil
      "[]" -> nil
      "false" -> nil
      "0" -> nil
      trimmed -> trimmed
    end
  end

  def blank_to_nil(value) when value in [0, [], false], do: nil

  def blank_to_nil(other), do: other
end
