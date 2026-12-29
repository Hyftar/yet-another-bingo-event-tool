// Dragging a tile of the board onto another to swap the two. Only tiles with a
// `data-tile-id` can be dragged, and they only have one while editing the layout.
//
// The server owns the order: a drag moves nothing in the DOM, it only offsets the
// tile being held. Sortable is no use here, since it puts things between others
// and dropping a tile back on its own square would not cancel.
//
// Whenever tiles end up somewhere else, by a swap, a shuffle or an undo, they
// slide there from where they were.
const HELD = ["z-10", "shadow-lg", "opacity-90"]
const TARGET = ["ring-2", "ring-primary"]

export const TileArranger = {
  mounted() {
    this.el.addEventListener("pointerdown", event => this.pickUp(event))
    this.el.addEventListener("pointermove", event => this.move(event))
    this.el.addEventListener("pointerup", event => this.drop(event))
    this.el.addEventListener("pointercancel", event => {
      if (this.holding(event)) this.putBack()
    })
    this.onKeydown = event => {
      if (event.key === "Escape" && this.drag && !this.drag.dropped) this.putBack()
    }
    window.addEventListener("keydown", this.onKeydown)
  },

  beforeUpdate() {
    this.remember()
  },

  // A patch takes off whatever was added to the held tile. It may also have ended
  // the editing, or removed the tile, and then there is nothing left to drag.
  updated() {
    if (this.drag && !this.drag.dropped) {
      if (this.tileId(this.drag.id)) this.showDrag()
      else this.putBack()
    }
    this.slide()
  },

  // An answer still being waited for is not coming anymore.
  disconnected() {
    this.putBack()
  },

  destroyed() {
    window.removeEventListener("keydown", this.onKeydown)
    cancelAnimationFrame(this.frame)
  },

  pickUp(event) {
    const tile = event.target.closest("[data-tile-id]")
    if (!tile || this.drag || !event.isPrimary || event.button !== 0) return

    this.el.setPointerCapture(event.pointerId)
    this.drag = {
      pointer: event.pointerId,
      id: tile.id,
      from: {x: event.clientX, y: event.clientY},
      by: {x: 0, y: 0},
      target: null,
    }
    this.showDrag()
  },

  move(event) {
    if (!this.holding(event)) return

    const {from, id} = this.drag
    this.drag.by = {x: event.clientX - from.x, y: event.clientY - from.y}
    this.drag.target = this.tileAt(event.clientX, event.clientY, id)
    this.showDrag()
  },

  // The tile stays where it was dropped until the server answers.
  drop(event) {
    if (!this.holding(event)) return

    this.move(event)
    const drag = this.drag
    const [id, other] = [this.tileId(drag.id), this.tileId(drag.target)]
    if (!id || !other) return this.putBack()

    drag.dropped = true
    this.pushEvent("swap-tiles", {id, with: other})
      .catch(() => {})
      // By then it may be another tile that is being held.
      .then(() => {
        if (this.drag === drag) this.putBack()
      })
  },

  // Lets go of the tile, which is back on its square unless a patch moved it.
  putBack() {
    if (!this.drag) return

    const {pointer} = this.drag
    this.remember()
    this.drag = null
    this.showDrag()
    if (this.el.hasPointerCapture(pointer)) this.el.releasePointerCapture(pointer)
    this.slide()
  },

  holding(event) {
    return this.drag && !this.drag.dropped && this.drag.pointer === event.pointerId
  },

  // What the server calls a tile, or nothing when it cannot be dragged.
  tileId(domId) {
    return document.getElementById(domId)?.dataset.tileId
  },

  showDrag() {
    this.el.classList.toggle("cursor-grabbing", Boolean(this.drag))

    for (const tile of this.el.children) {
      const held = tile.id === this.drag?.id
      const target = Boolean(this.drag) && tile.id === this.drag.target
      HELD.forEach(name => tile.classList.toggle(name, held))
      TARGET.forEach(name => tile.classList.toggle(name, target))
      tile.style.transform = held ? `translate(${this.drag.by.x}px, ${this.drag.by.y}px)` : ""
    }
  },

  tileAt(x, y, exceptId) {
    const tile = [...this.el.children].find(tile => {
      const {left, right, top, bottom} = tile.getBoundingClientRect()
      return tile.id !== exceptId && x >= left && x <= right && y >= top && y <= bottom
    })
    return tile ? tile.id : null
  },

  // Only the first call before a `slide` counts, being the one that saw the tiles
  // where they are on screen.
  remember() {
    this.before ??= new Map(
      [...this.el.children].map(tile => [tile.id, tile.getBoundingClientRect()])
    )
  },

  // On the next frame, once every hook is done with the patch.
  slide() {
    cancelAnimationFrame(this.frame)
    this.frame = requestAnimationFrame(() => {
      const before = this.before
      this.before = null
      if (!before || window.matchMedia("(prefers-reduced-motion: reduce)").matches) return

      for (const tile of this.el.children) {
        const from = before.get(tile.id)
        if (!from || tile.id === this.drag?.id) continue

        const to = tile.getBoundingClientRect()
        const [x, y] = [from.left - to.left, from.top - to.top]
        if (Math.abs(x) < 1 && Math.abs(y) < 1) continue

        tile.animate([{transform: `translate(${x}px, ${y}px)`}, {transform: "none"}], {
          duration: 250,
          easing: "ease-out",
        })
      }
    })
  },
}
