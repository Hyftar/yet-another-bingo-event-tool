import Sortable from "sortablejs"

// Drag and drop for the goals and groups of a tile. Mounted on the list inside
// every group; sharing one `group` name is what lets things move between them.
//
// The server owns the order. Sortable moves the element as a preview, so on drop
// it is put back where it came from before the move is pushed: LiveView then
// patches a DOM that still matches its last render, and a refused move needs no
// undoing.
export const RequirementSortable = {
  mounted() {
    this.sortable = Sortable.create(this.el, {
      group: "requirements",
      handle: "[data-drag-handle]",
      draggable: "[data-requirement-id]",
      animation: 150,
      fallbackOnBody: true,
      // Without this, a nested list takes over as soon as the pointer touches it
      // and there is no way to drop beside a group rather than into it.
      swapThreshold: 0.65,
      emptyInsertThreshold: 12,
      ghostClass: "opacity-40",
      onStart: ({item}) => {
        this.origin = {parent: item.parentNode, next: item.nextSibling}
      },
      onEnd: ({item, to, from, oldDraggableIndex, newDraggableIndex}) => {
        const {parent, next} = this.origin
        parent.insertBefore(item, next)

        if (to === from && oldDraggableIndex === newDraggableIndex) return

        this.pushEvent("move-requirement", {
          id: item.dataset.requirementId,
          parent_id: to.dataset.parentId,
          index: newDraggableIndex,
        })
      },
    })
  },

  destroyed() {
    this.sortable.destroy()
  },
}
