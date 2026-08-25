defmodule Yabet.Discord.Response do
  @moduledoc """
  Interaction response payloads, by name instead of by magic number.

  Discord's response types and message flags are integers on the wire
  (`4` is a message, `64` makes it ephemeral); naming them here keeps the numbers
  out of the handlers.

  ## Deferring

  An interaction has to be acknowledged within three seconds, and registering
  hits the Wise Old Man API, which regularly takes longer than that. So every
  command is deferred first (`defer/0`) and the real answer replaces the
  placeholder afterwards. The deferred acknowledgement is public, which means the
  eventual answer is too -- including refusals. That is the right trade in a
  registration channel, where an organiser seeing "that name is not on the
  hiscores" is useful rather than embarrassing.
  """

  @message 4
  @deferred_message 5
  @ephemeral 64

  @doc "A public message."
  @spec message(String.t()) :: map()
  def message(content), do: %{type: @message, data: %{content: content}}

  @doc "A message only the invoking player sees."
  @spec ephemeral(String.t()) :: map()
  def ephemeral(content), do: %{type: @message, data: %{content: content, flags: @ephemeral}}

  @doc "Acknowledges the interaction and buys fifteen minutes to answer it."
  @spec defer() :: map()
  def defer, do: %{type: @deferred_message, data: %{}}

  @doc "The body of a follow-up edit, which carries no response type of its own."
  @spec content(String.t()) :: map()
  def content(content), do: %{content: content}
end
