defmodule Yabet.Utils.Wrap do
  def wrap(content, atom), do: {atom, content}
  def unwrap({atom, content}, atom), do: content
end
