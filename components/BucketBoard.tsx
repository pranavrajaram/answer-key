'use client'

import { useMemo, useState } from 'react'
import Link from 'next/link'
import { useRouter } from 'next/navigation'
import {
  DndContext,
  DragOverlay,
  KeyboardSensor,
  PointerSensor,
  closestCorners,
  useDroppable,
  useSensor,
  useSensors,
  type DragEndEvent,
  type DragOverEvent,
  type DragStartEvent,
} from '@dnd-kit/core'
import {
  SortableContext,
  arrayMove,
  sortableKeyboardCoordinates,
  useSortable,
  verticalListSortingStrategy,
} from '@dnd-kit/sortable'
import { CSS } from '@dnd-kit/utilities'
import { createClient } from '@/lib/supabase/client'
import { UNSORTED, type BucketCategory, type BucketItem } from '@/lib/bucketList'

type Containers = Record<string, string[]>

interface Props {
  initialCategories: BucketCategory[]
  initialItems: BucketItem[]
  photoCounts: Record<string, number>
  previewMode: boolean
  currentUserId: string
}

/** Keep each category's order, but with checked-off items sunk to the bottom. */
function doneLast(ids: string[], byId: Record<string, BucketItem>): string[] {
  return [...ids.filter(id => !byId[id]?.done), ...ids.filter(id => byId[id]?.done)]
}

function buildContainers(categories: BucketCategory[], items: BucketItem[]): Containers {
  const out: Containers = { [UNSORTED]: [] }
  for (const c of categories) out[c.id] = []
  const sorted = [...items].sort((a, b) => Number(a.done) - Number(b.done) || a.position - b.position)
  for (const item of sorted) {
    const key = item.category_id && out[item.category_id] ? item.category_id : UNSORTED
    out[key].push(item.id)
  }
  return out
}

// ── Pieces ─────────────────────────────────────────────────────

export function Bullet({ done, className = '' }: { done: boolean; className?: string }) {
  return done ? (
    <span className={`flex h-5 w-5 shrink-0 items-center justify-center rounded-full bg-teal-600 text-white dark:bg-teal-500 ${className}`}>
      <svg viewBox="0 0 16 16" className="h-3 w-3" fill="none" stroke="currentColor" strokeWidth={2.5} aria-hidden>
        <path d="M3.5 8.5l3 3 6-7" strokeLinecap="round" strokeLinejoin="round" />
      </svg>
      <span className="sr-only">Done</span>
    </span>
  ) : (
    <span className={`h-5 w-5 shrink-0 rounded-full border-2 border-stone-300 dark:border-stone-600 ${className}`}>
      <span className="sr-only">Not done</span>
    </span>
  )
}

function GripIcon() {
  return (
    <svg viewBox="0 0 16 16" className="h-4 w-4" fill="currentColor" aria-hidden>
      {[3, 8, 13].map(y => (
        <g key={y}>
          <circle cx={5.5} cy={y} r={1.3} />
          <circle cx={10.5} cy={y} r={1.3} />
        </g>
      ))}
    </svg>
  )
}

function RowContent({
  item,
  photos,
  handle,
  onToggleDone,
}: {
  item: BucketItem
  photos: number
  handle?: React.ReactNode
  onToggleDone?: () => void
}) {
  return (
    <>
      {onToggleDone ? (
        <button
          type="button"
          onClick={onToggleDone}
          aria-pressed={item.done}
          aria-label={item.done ? `Mark "${item.title}" as not done` : `Check off "${item.title}"`}
          className="group/bullet flex shrink-0 items-center self-stretch py-2.5 pl-3 pr-3"
        >
          <Bullet
            done={item.done}
            className={item.done ? '' : 'transition-colors group-hover/bullet:border-teal-500 dark:group-hover/bullet:border-teal-400'}
          />
        </button>
      ) : (
        <span className="flex shrink-0 items-center py-2.5 pl-3 pr-3">
          <Bullet done={item.done} />
        </span>
      )}
      <Link
        href={`/bucket-list/${item.id}`}
        prefetch={false}
        className="flex min-w-0 flex-1 items-center gap-3 py-2.5"
      >
        <span
          className={`min-w-0 flex-1 break-words text-sm ${
            item.done ? 'text-stone-500 dark:text-stone-400' : 'font-medium text-stone-900 dark:text-stone-100'
          }`}
        >
          {item.title}
        </span>
        {(photos > 0 || item.description) && (
          <span className="flex shrink-0 items-center gap-1 text-xs text-stone-400 dark:text-stone-500">
            {photos > 0 ? (
              <>
                <svg viewBox="0 0 16 16" className="h-3.5 w-3.5" fill="none" stroke="currentColor" strokeWidth={1.5} aria-hidden>
                  <rect x={1.5} y={3.5} width={13} height={10} rx={2} />
                  <circle cx={8} cy={8.5} r={2.5} />
                  <path d="M5.5 3.5l1-2h3l1 2" />
                </svg>
                {photos}
              </>
            ) : (
              <svg viewBox="0 0 16 16" className="h-3.5 w-3.5" fill="none" stroke="currentColor" strokeWidth={1.5} aria-label="Has notes">
                <path d="M3 4h10M3 8h10M3 12h6" strokeLinecap="round" />
              </svg>
            )}
          </span>
        )}
      </Link>
      {handle}
    </>
  )
}

function SortableRow({ item, photos, onToggleDone }: { item: BucketItem; photos: number; onToggleDone: () => void }) {
  const { attributes, listeners, setNodeRef, setActivatorNodeRef, transform, transition, isDragging } = useSortable({
    id: item.id,
  })
  return (
    <li
      ref={setNodeRef}
      style={{ transform: CSS.Transform.toString(transform), transition }}
      className={`flex items-center rounded-xl transition-colors hover:bg-white/80 dark:hover:bg-stone-800/50 ${
        isDragging ? 'opacity-30' : ''
      }`}
    >
      <RowContent
        item={item}
        photos={photos}
        onToggleDone={onToggleDone}
        handle={
          <button
            ref={setActivatorNodeRef}
            {...attributes}
            {...listeners}
            type="button"
            aria-label={`Drag ${item.title}`}
            className="flex h-10 w-10 shrink-0 cursor-grab touch-none items-center justify-center rounded-lg text-stone-300 hover:text-stone-500 active:cursor-grabbing dark:text-stone-600 dark:hover:text-stone-400"
          >
            <GripIcon />
          </button>
        }
      />
    </li>
  )
}

function CategorySection({
  id,
  name,
  itemIds,
  itemsById,
  photoCounts,
  collapsed,
  onToggle,
  onRename,
  onDelete,
  onToggleDone,
}: {
  id: string
  name: string
  itemIds: string[]
  itemsById: Record<string, BucketItem>
  photoCounts: Record<string, number>
  collapsed: boolean
  onToggle: () => void
  onRename?: () => void
  onDelete?: () => void
  onToggleDone: (itemId: string) => void
}) {
  const { setNodeRef, isOver } = useDroppable({ id })
  const [menuOpen, setMenuOpen] = useState(false)
  const doneCount = itemIds.filter(i => itemsById[i]?.done).length

  return (
    <section
      ref={setNodeRef}
      className={`ak-card p-2 transition-colors sm:p-3 ${isOver ? 'ring-2 ring-teal-500/40' : ''}`}
    >
      <div className="flex items-center gap-2 px-2 py-1.5">
        <button type="button" onClick={onToggle} className="flex min-w-0 flex-1 items-center gap-2 text-left">
          <svg
            viewBox="0 0 16 16"
            className={`h-3.5 w-3.5 shrink-0 text-stone-400 transition-transform ${collapsed ? '-rotate-90' : ''}`}
            fill="none"
            stroke="currentColor"
            strokeWidth={2}
            aria-hidden
          >
            <path d="M4 6l4 4 4-4" strokeLinecap="round" strokeLinejoin="round" />
          </svg>
          <h2 className="truncate font-semibold text-stone-950 dark:text-stone-100">{name}</h2>
          <span className="shrink-0 text-xs tabular-nums text-stone-400 dark:text-stone-500">
            {doneCount}/{itemIds.length}
          </span>
        </button>
        {(onRename || onDelete) && (
          <div className="flex shrink-0 items-center gap-1">
            {menuOpen && (
              <>
                {onRename && (
                  <button type="button" onClick={() => { setMenuOpen(false); onRename() }} className="rounded-lg px-2 py-1 text-xs font-medium text-stone-500 hover:bg-stone-100 hover:text-stone-900 dark:text-stone-400 dark:hover:bg-stone-800 dark:hover:text-stone-100">
                    Rename
                  </button>
                )}
                {onDelete && (
                  <button type="button" onClick={() => { setMenuOpen(false); onDelete() }} className="rounded-lg px-2 py-1 text-xs font-medium text-red-600 hover:bg-red-50 dark:text-red-400 dark:hover:bg-red-500/10">
                    Delete
                  </button>
                )}
              </>
            )}
            <button
              type="button"
              onClick={() => setMenuOpen(o => !o)}
              aria-label={`${name} options`}
              className="flex h-8 w-8 items-center justify-center rounded-lg text-stone-400 hover:bg-stone-100 hover:text-stone-700 dark:hover:bg-stone-800 dark:hover:text-stone-200"
            >
              <svg viewBox="0 0 16 16" className="h-4 w-4" fill="currentColor" aria-hidden>
                <circle cx={3} cy={8} r={1.4} />
                <circle cx={8} cy={8} r={1.4} />
                <circle cx={13} cy={8} r={1.4} />
              </svg>
            </button>
          </div>
        )}
      </div>

      {!collapsed && (
        <SortableContext id={id} items={itemIds} strategy={verticalListSortingStrategy}>
          <ul className="min-h-12">
            {itemIds.map(itemId => (
              <SortableRow
                key={itemId}
                item={itemsById[itemId]}
                photos={photoCounts[itemId] ?? 0}
                onToggleDone={() => onToggleDone(itemId)}
              />
            ))}
            {itemIds.length === 0 && (
              <li className="mx-1 my-1 rounded-xl border border-dashed border-stone-300/80 px-3 py-3 text-center text-xs text-stone-400 dark:border-stone-600/60 dark:text-stone-500">
                Drag items here
              </li>
            )}
          </ul>
        </SortableContext>
      )}
    </section>
  )
}

// ── Board ──────────────────────────────────────────────────────

export default function BucketBoard({ initialCategories, initialItems, photoCounts, previewMode, currentUserId }: Props) {
  const router = useRouter()
  const supabase = useMemo(() => createClient(), [])

  const [categories, setCategories] = useState(initialCategories)
  const [itemsById, setItemsById] = useState<Record<string, BucketItem>>(() =>
    Object.fromEntries(initialItems.map(i => [i.id, i])),
  )
  const [containers, setContainers] = useState<Containers>(() => buildContainers(initialCategories, initialItems))
  const [activeId, setActiveId] = useState<string | null>(null)
  const [startContainer, setStartContainer] = useState<string | null>(null)
  const [collapsed, setCollapsed] = useState<Set<string>>(new Set())
  const [newTitle, setNewTitle] = useState('')
  const [adding, setAdding] = useState(false)

  const sensors = useSensors(
    useSensor(PointerSensor, { activationConstraint: { distance: 4 } }),
    useSensor(KeyboardSensor, { coordinateGetter: sortableKeyboardCoordinates }),
  )

  function findContainer(id: string): string | undefined {
    if (id in containers) return id
    return Object.keys(containers).find(key => containers[key].includes(id))
  }

  function handleDragStart({ active }: DragStartEvent) {
    setActiveId(String(active.id))
    setStartContainer(findContainer(String(active.id)) ?? null)
  }

  function handleDragOver({ active, over }: DragOverEvent) {
    if (!over) return
    const activeKey = findContainer(String(active.id))
    const overKey = findContainer(String(over.id))
    if (!activeKey || !overKey || activeKey === overKey) return

    setContainers(prev => {
      const from = prev[activeKey].filter(id => id !== active.id)
      const to = [...prev[overKey]]
      const overIndex = to.indexOf(String(over.id))
      to.splice(overIndex >= 0 ? overIndex : to.length, 0, String(active.id))
      return { ...prev, [activeKey]: from, [overKey]: to }
    })
  }

  async function handleDragEnd({ active, over }: DragEndEvent) {
    setActiveId(null)
    const id = String(active.id)
    const activeKey = findContainer(id)
    if (!activeKey) return

    let next = containers
    if (over) {
      const overKey = findContainer(String(over.id))
      if (overKey === activeKey && over.id !== active.id && !(String(over.id) in containers)) {
        const list = containers[activeKey]
        next = { ...containers, [activeKey]: arrayMove(list, list.indexOf(id), list.indexOf(String(over.id))) }
        setContainers(next)
      }
    }

    // Checked-off items always stay at the bottom of their category.
    const touched = new Set([activeKey, startContainer ?? activeKey])
    for (const key of touched) next = { ...next, [key]: doneLast(next[key], itemsById) }
    setContainers(next)

    // Save the new order of every category this drag touched.
    const updates: { id: string; category_id: string | null; position: number }[] = []
    for (const key of touched) {
      next[key].forEach((itemId, position) => {
        updates.push({ id: itemId, category_id: key === UNSORTED ? null : key, position })
      })
    }
    setItemsById(prev => {
      const copy = { ...prev }
      for (const u of updates) copy[u.id] = { ...copy[u.id], category_id: u.category_id, position: u.position }
      return copy
    })
    setStartContainer(null)

    if (previewMode || updates.length === 0) return
    const { error } = await supabase.rpc('bucket_move_items', { updates })
    if (error) {
      alert(`Couldn't save that move: ${error.message}`)
      router.refresh()
    }
  }

  async function toggleDone(id: string) {
    const before = itemsById[id]
    if (!before) return
    const done = !before.done
    const changes = {
      done,
      done_at: done ? new Date().toISOString() : null,
      done_by: done ? currentUserId : null,
    }
    const key = findContainer(id)
    if (!key) return

    // Checked off → bottom of its category. Unchecked → bottom of the
    // not-done items, just above the checked-off ones.
    const nextById = { ...itemsById, [id]: { ...before, ...changes } }
    const rest = containers[key].filter(i => i !== id)
    const order = doneLast(done ? [...rest, id] : [id, ...rest], nextById)
    if (!done) {
      const undone = order.filter(i => !nextById[i].done && i !== id)
      order.splice(0, order.length, ...undone, id, ...order.filter(i => nextById[i].done))
    }
    order.forEach((itemId, position) => {
      nextById[itemId] = { ...nextById[itemId], position }
    })

    // Update the screen right away; undo if the save fails.
    const prevContainers = containers
    const prevById = itemsById
    setItemsById(nextById)
    setContainers({ ...containers, [key]: order })
    if (previewMode) return

    const [{ error }, { error: orderError }] = await Promise.all([
      supabase.from('bucket_items').update({ ...changes, updated_at: new Date().toISOString() }).eq('id', id),
      supabase.rpc('bucket_move_items', {
        updates: order.map((itemId, position) => ({
          id: itemId,
          category_id: key === UNSORTED ? null : key,
          position,
        })),
      }),
    ])
    if (error || orderError) {
      setItemsById(prevById)
      setContainers(prevContainers)
      alert(`Couldn't save that: ${(error ?? orderError)!.message}`)
    }
  }

  async function addCategory() {
    if (previewMode) return alert('Categories can be added once the bucket list is set up in Supabase.')
    const name = prompt('New category name')?.trim()
    if (!name) return
    const position = categories.length ? Math.max(...categories.map(c => c.position)) + 1 : 0
    const { data, error } = await supabase
      .from('bucket_categories')
      .insert({ name, position })
      .select('id, name, position')
      .single()
    if (error || !data) return alert(error?.message ?? 'Could not add category')
    setCategories(prev => [...prev, data as BucketCategory])
    setContainers(prev => ({ ...prev, [data.id]: [] }))
  }

  async function renameCategory(cat: BucketCategory) {
    if (previewMode) return alert('Categories can be renamed once the bucket list is set up in Supabase.')
    const name = prompt('Rename category', cat.name)?.trim()
    if (!name || name === cat.name) return
    const { error } = await supabase.from('bucket_categories').update({ name }).eq('id', cat.id)
    if (error) return alert(error.message)
    setCategories(prev => prev.map(c => (c.id === cat.id ? { ...c, name } : c)))
  }

  async function deleteCategory(cat: BucketCategory) {
    if (previewMode) return alert('Categories can be deleted once the bucket list is set up in Supabase.')
    const count = containers[cat.id]?.length ?? 0
    if (!confirm(`Delete "${cat.name}"?${count ? ` Its ${count} item${count === 1 ? '' : 's'} will move to Unsorted.` : ''}`)) return
    const { error } = await supabase.from('bucket_categories').delete().eq('id', cat.id)
    if (error) return alert(error.message)
    setCategories(prev => prev.filter(c => c.id !== cat.id))
    setContainers(prev => {
      const { [cat.id]: moved = [], ...rest } = prev
      return { ...rest, [UNSORTED]: [...rest[UNSORTED], ...moved] }
    })
  }

  async function addItem(e: React.FormEvent) {
    e.preventDefault()
    const title = newTitle.trim()
    if (!title) return
    if (previewMode) return alert('Items can be added once the bucket list is set up in Supabase.')
    setAdding(true)
    const position = containers[UNSORTED].length
    const { data, error } = await supabase
      .from('bucket_items')
      .insert({ title, position })
      .select('id, title, description, category_id, position, done, done_at, done_by')
      .single()
    setAdding(false)
    if (error || !data) return alert(error?.message ?? 'Could not add item')
    setItemsById(prev => ({ ...prev, [data.id]: data as BucketItem }))
    setContainers(prev => ({ ...prev, [UNSORTED]: [...prev[UNSORTED], data.id] }))
    setNewTitle('')
  }

  function toggle(id: string) {
    setCollapsed(prev => {
      const next = new Set(prev)
      if (next.has(id)) next.delete(id)
      else next.add(id)
      return next
    })
  }

  const ordered = [...categories].sort((a, b) => a.position - b.position)
  const activeItem = activeId ? itemsById[activeId] : null
  const allItems = Object.values(itemsById)
  const doneCount = allItems.filter(i => i.done).length
  const pct = allItems.length ? Math.round((doneCount / allItems.length) * 100) : 0

  return (
    <div>
      <div className="ak-card mb-6 p-4">
        <div className="mb-2 flex items-baseline justify-between text-sm">
          <span className="font-semibold text-stone-950 dark:text-stone-100">
            {doneCount} of {allItems.length} done
          </span>
          <span className="tabular-nums text-stone-500 dark:text-stone-400">{pct}%</span>
        </div>
        <div className="h-2 overflow-hidden rounded-full bg-stone-200/80 dark:bg-stone-700/60">
          <div className="h-full rounded-full bg-teal-600 transition-all duration-300 dark:bg-teal-500" style={{ width: `${pct}%` }} />
        </div>
      </div>

      <DndContext
        id="bucket-board"
        sensors={sensors}
        collisionDetection={closestCorners}
        onDragStart={handleDragStart}
        onDragOver={handleDragOver}
        onDragEnd={handleDragEnd}
        onDragCancel={() => { setActiveId(null); setStartContainer(null) }}
      >
        <div className="space-y-4">
          {ordered.map(cat => (
            <CategorySection
              key={cat.id}
              id={cat.id}
              name={cat.name}
              itemIds={containers[cat.id] ?? []}
              itemsById={itemsById}
              photoCounts={photoCounts}
              collapsed={collapsed.has(cat.id)}
              onToggle={() => toggle(cat.id)}
              onRename={() => renameCategory(cat)}
              onDelete={() => deleteCategory(cat)}
              onToggleDone={toggleDone}
            />
          ))}

          <button
            type="button"
            onClick={addCategory}
            className="w-full rounded-2xl border border-dashed border-stone-300 py-3 text-sm font-semibold text-stone-500 transition-colors hover:border-teal-500 hover:text-teal-700 dark:border-stone-600 dark:text-stone-400 dark:hover:border-teal-400 dark:hover:text-teal-300"
          >
            + New category
          </button>

          <CategorySection
            id={UNSORTED}
            name="Unsorted"
            itemIds={containers[UNSORTED]}
            itemsById={itemsById}
            photoCounts={photoCounts}
            collapsed={collapsed.has(UNSORTED)}
            onToggle={() => toggle(UNSORTED)}
            onToggleDone={toggleDone}
          />
        </div>

        <DragOverlay>
          {activeItem ? (
            <div className="flex items-center rounded-xl bg-[var(--ak-surface-solid)] shadow-lg ring-1 ring-stone-200 dark:ring-stone-700">
              <RowContent
                item={activeItem}
                photos={photoCounts[activeItem.id] ?? 0}
                handle={
                  <span className="flex h-10 w-10 shrink-0 cursor-grabbing items-center justify-center text-stone-400">
                    <GripIcon />
                  </span>
                }
              />
            </div>
          ) : null}
        </DragOverlay>
      </DndContext>

      <form onSubmit={addItem} className="mt-4 flex gap-2">
        <input
          value={newTitle}
          onChange={e => setNewTitle(e.target.value)}
          placeholder="Add something to the list…"
          maxLength={200}
          className="ak-field"
        />
        <button type="submit" disabled={adding || !newTitle.trim()} className="ak-button-primary shrink-0">
          {adding ? 'Adding…' : 'Add'}
        </button>
      </form>
    </div>
  )
}
