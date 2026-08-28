defmodule Yabet.Utils.Form do
  defmacro blank?(value), do: value in [nil, ""]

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
