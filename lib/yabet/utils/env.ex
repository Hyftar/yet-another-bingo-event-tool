defmodule Yabet.Utils.Env do
  def fetch_env(var) do
    case System.get_env(var) do
      value when is_binary(value) and value != "" -> {:ok, value}
      _missing -> {:error, {:missing_env, var}}
    end
  end
end
