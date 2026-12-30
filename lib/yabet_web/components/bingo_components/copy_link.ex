defmodule YabetWeb.BingoComponents.CopyLink do
  @moduledoc """
  A link to hand to somebody, with a button that copies it.
  """
  use Phoenix.Component
  use Gettext, backend: YabetWeb.Gettext

  import YabetWeb.CoreComponents, only: [icon: 1]

  attr :id, :string, required: true
  attr :url, :string, required: true
  attr :label, :string, required: true, doc: "what the link is, for screen readers"

  # The button is left alone by updates, since the hook changes what it says.
  def copy_link(assigns) do
    ~H"""
    <div id={@id} phx-hook=".CopyLink" class="join w-full">
      <input
        id={"#{@id}-url"}
        type="text"
        readonly
        value={@url}
        aria-label={@label}
        class="input input-sm join-item min-w-0 flex-1 font-mono text-xs text-base-content"
      />
      <button
        id={"#{@id}-copy"}
        type="button"
        phx-update="ignore"
        class="btn btn-sm btn-primary join-item"
      >
        <span data-idle class="inline-flex items-center gap-1">
          <.icon name="hero-clipboard" class="size-4" /> {dgettext("bingo", "Copy")}
        </span>
        <span data-copied hidden>{dgettext("bingo", "Copied")}</span>
      </button>
      <span id={"#{@id}-status"} phx-update="ignore" role="status" class="sr-only"></span>
    </div>
    <script :type={Phoenix.LiveView.ColocatedHook} name=".CopyLink">
      export default {
        mounted() {
          const input = this.el.querySelector("input")
          const button = this.el.querySelector("button")
          const idle = button.querySelector("[data-idle]")
          const copied = button.querySelector("[data-copied]")
          const status = this.el.querySelector("[role=status]")
          const show = done => {
            idle.hidden = done
            copied.hidden = !done
            status.textContent = done ? copied.textContent : ""
          }

          input.addEventListener("focus", () => input.select())
          button.addEventListener("click", async () => {
            // Browsers only have a clipboard over HTTPS, and may refuse it. The link is
            // then left selected, to be copied by hand.
            let done = false
            try {
              await navigator.clipboard.writeText(input.value)
              done = true
            } catch {
              input.focus()
              input.select()
              done = document.execCommand("copy")
            }
            if (!done) return
            show(true)
            clearTimeout(this.timer)
            this.timer = setTimeout(() => show(false), 2000)
          })
        },
        destroyed() {
          clearTimeout(this.timer)
        }
      }
    </script>
    """
  end
end
