'use client'

import { useMemo, useRef, useState } from 'react'
import { useRouter } from 'next/navigation'
import { createClient } from '@/lib/supabase/client'
import { PHOTO_BUCKET, type BucketCategory, type BucketItem } from '@/lib/bucketList'
import { Bullet } from '@/components/BucketBoard'

export interface EditorPhoto {
  id: string
  path: string
  url: string
  uploadedBy: string | null
  uploaderName: string | null
  createdAt: string
}

interface Props {
  item: BucketItem
  categories: BucketCategory[]
  photos: EditorPhoto[]
  currentUserId: string
  doneByName: string | null
  previewMode: boolean
}

const MAX_SIDE = 2000

/** Shrink big phone photos to at most 2000px on the long side, as JPEG. */
async function resizeImage(file: File): Promise<Blob> {
  try {
    const bitmap = await createImageBitmap(file)
    const scale = Math.min(1, MAX_SIDE / Math.max(bitmap.width, bitmap.height))
    const canvas = document.createElement('canvas')
    canvas.width = Math.round(bitmap.width * scale)
    canvas.height = Math.round(bitmap.height * scale)
    canvas.getContext('2d')!.drawImage(bitmap, 0, 0, canvas.width, canvas.height)
    bitmap.close()
    const blob = await new Promise<Blob | null>(resolve => canvas.toBlob(resolve, 'image/jpeg', 0.85))
    return blob ?? file
  } catch {
    return file
  }
}

function formatDate(iso: string) {
  return new Date(iso).toLocaleDateString('en-US', { month: 'short', day: 'numeric', year: 'numeric' })
}

export default function BucketItemEditor({ item, categories, photos, currentUserId, doneByName, previewMode }: Props) {
  const router = useRouter()
  const supabase = useMemo(() => createClient(), [])
  const fileInput = useRef<HTMLInputElement>(null)

  const [title, setTitle] = useState(item.title)
  const [done, setDone] = useState(item.done)
  const [doneAt, setDoneAt] = useState(item.done_at)
  const [doneBy, setDoneBy] = useState(doneByName)
  const [categoryId, setCategoryId] = useState(item.category_id ?? '')
  const [description, setDescription] = useState(item.description)
  const [savedDescription, setSavedDescription] = useState(item.description)
  const [busy, setBusy] = useState<string | null>(null)
  const [error, setError] = useState<string | null>(null)

  const blocked = () => {
    if (previewMode) setError('This turns on once the bucket list is set up in Supabase.')
    return previewMode
  }

  async function update(fields: Partial<BucketItem>, label: string) {
    setBusy(label)
    setError(null)
    const { error: err } = await supabase
      .from('bucket_items')
      .update({ ...fields, updated_at: new Date().toISOString() })
      .eq('id', item.id)
    setBusy(null)
    if (err) setError(err.message)
    return !err
  }

  async function toggleDone() {
    if (blocked()) return
    const next = !done
    const at = next ? new Date().toISOString() : null
    const ok = await update({ done: next, done_at: at, done_by: next ? currentUserId : null }, 'done')
    if (ok) {
      setDone(next)
      setDoneAt(at)
      setDoneBy(next ? 'you' : null)
      router.refresh()
    }
  }

  async function changeCategory(value: string) {
    if (blocked()) return
    // Put it at the bottom of its new category.
    const ok = await update({ category_id: value || null, position: Date.now() / 1000 }, 'category')
    if (ok) setCategoryId(value)
  }

  async function saveDescription() {
    if (blocked()) return
    if (await update({ description }, 'description')) setSavedDescription(description)
  }

  async function rename() {
    if (blocked()) return
    const next = prompt('Rename this item', title)?.trim()
    if (!next || next === title) return
    if (await update({ title: next }, 'title')) setTitle(next)
  }

  async function uploadPhotos(files: FileList | null) {
    if (!files?.length || blocked()) return
    setBusy('photos')
    setError(null)
    for (const file of Array.from(files)) {
      const blob = await resizeImage(file)
      const ext = blob.type === 'image/jpeg' ? 'jpg' : (file.name.split('.').pop() || 'jpg').toLowerCase()
      const path = `${item.id}/${crypto.randomUUID()}.${ext}`
      const { error: upErr } = await supabase.storage
        .from(PHOTO_BUCKET)
        .upload(path, blob, { contentType: blob.type || file.type, upsert: false })
      if (upErr) {
        setError(`Couldn't upload ${file.name}: ${upErr.message}`)
        continue
      }
      const { error: rowErr } = await supabase
        .from('bucket_photos')
        .insert({ item_id: item.id, path, uploaded_by: currentUserId })
      if (rowErr) {
        await supabase.storage.from(PHOTO_BUCKET).remove([path])
        setError(rowErr.message)
      }
    }
    setBusy(null)
    if (fileInput.current) fileInput.current.value = ''
    router.refresh()
  }

  async function deletePhoto(photo: EditorPhoto) {
    if (!confirm('Delete this photo?')) return
    setBusy(`photo-${photo.id}`)
    const { error: rowErr } = await supabase.from('bucket_photos').delete().eq('id', photo.id)
    if (!rowErr) await supabase.storage.from(PHOTO_BUCKET).remove([photo.path])
    setBusy(null)
    if (rowErr) setError(rowErr.message)
    else router.refresh()
  }

  const descriptionDirty = description !== savedDescription

  return (
    <div className="space-y-5">
      <div className="ak-card p-5">
        <div className="flex items-start gap-3">
          <Bullet done={done} className="mt-1 h-6 w-6" />
          <div className="min-w-0 flex-1">
            <h1 className="break-words text-2xl font-semibold tracking-tight text-stone-950 dark:text-stone-100">{title}</h1>
            <p className="mt-1 text-sm text-stone-500 dark:text-stone-400">
              {done
                ? `Checked off${doneAt ? ` ${formatDate(doneAt)}` : ''}${doneBy ? ` by ${doneBy}` : ''}`
                : 'Not done yet'}
            </p>
          </div>
          <button type="button" onClick={rename} className="shrink-0 text-xs text-stone-400 hover:text-stone-700 dark:hover:text-stone-200">
            Rename
          </button>
        </div>

        <div className="mt-5 flex flex-wrap items-center gap-3">
          <button
            type="button"
            onClick={toggleDone}
            disabled={busy === 'done'}
            className={done ? 'ak-button-secondary' : 'ak-button-primary'}
          >
            {busy === 'done' ? 'Saving…' : done ? 'Mark as not done' : 'Check it off'}
          </button>

          <label className="flex items-center gap-2 text-sm text-stone-500 dark:text-stone-400">
            Category
            <select
              value={categoryId}
              onChange={e => changeCategory(e.target.value)}
              disabled={busy === 'category'}
              className="ak-field w-auto py-1.5"
            >
              <option value="">Unsorted</option>
              {categories.map(c => (
                <option key={c.id} value={c.id}>{c.name}</option>
              ))}
            </select>
          </label>
        </div>
      </div>

      <div className="ak-card p-5">
        <h2 className="mb-2 font-semibold text-stone-900 dark:text-stone-100">What happened</h2>
        <textarea
          value={description}
          onChange={e => setDescription(e.target.value)}
          placeholder="Tell the story: when, who was there, how it went…"
          rows={6}
          maxLength={5000}
          className="ak-field resize-y leading-relaxed"
        />
        <div className="mt-2 flex items-center justify-end gap-3">
          {!descriptionDirty && savedDescription && busy !== 'description' && (
            <span className="text-xs text-stone-400 dark:text-stone-500">Saved</span>
          )}
          <button
            type="button"
            onClick={saveDescription}
            disabled={!descriptionDirty || busy === 'description'}
            className="ak-button-primary"
          >
            {busy === 'description' ? 'Saving…' : 'Save'}
          </button>
        </div>
      </div>

      <div className="ak-card p-5">
        <div className="mb-3 flex items-center justify-between gap-3">
          <h2 className="font-semibold text-stone-900 dark:text-stone-100">
            Photos {photos.length > 0 && <span className="text-sm font-normal text-stone-400">({photos.length})</span>}
          </h2>
          <button
            type="button"
            onClick={() => (blocked() ? null : fileInput.current?.click())}
            disabled={busy === 'photos'}
            className="ak-button-secondary"
          >
            {busy === 'photos' ? 'Uploading…' : 'Add photos'}
          </button>
          <input
            ref={fileInput}
            type="file"
            accept="image/*"
            multiple
            className="hidden"
            onChange={e => uploadPhotos(e.target.files)}
          />
        </div>

        {photos.length === 0 ? (
          <p className="py-6 text-center text-sm text-stone-400 dark:text-stone-500">No photos yet.</p>
        ) : (
          <div className="grid grid-cols-2 gap-2 sm:grid-cols-3">
            {photos.map(photo => (
              <figure key={photo.id} className="group relative overflow-hidden rounded-xl bg-stone-100 dark:bg-stone-800">
                <a href={photo.url} target="_blank" rel="noreferrer">
                  {/* eslint-disable-next-line @next/next/no-img-element -- private, expiring Supabase links */}
                  <img src={photo.url} alt={`Photo for ${title}`} loading="lazy" className="aspect-square w-full object-cover" />
                </a>
                <figcaption className="flex items-center justify-between gap-2 px-2 py-1.5 text-[11px] text-stone-500 dark:text-stone-400">
                  <span className="truncate">{photo.uploaderName ?? 'someone'}</span>
                  {photo.uploadedBy === currentUserId && (
                    <button
                      type="button"
                      onClick={() => deletePhoto(photo)}
                      disabled={busy === `photo-${photo.id}`}
                      className="shrink-0 hover:text-red-600 dark:hover:text-red-400"
                    >
                      Delete
                    </button>
                  )}
                </figcaption>
              </figure>
            ))}
          </div>
        )}
      </div>

      {error && <p className="text-sm text-red-600 dark:text-red-400">{error}</p>}
    </div>
  )
}
