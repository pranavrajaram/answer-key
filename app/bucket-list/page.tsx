import { redirect } from 'next/navigation'
import { createClient } from '@/lib/supabase/server'
import {
  PREVIEW_CATEGORIES,
  PREVIEW_ITEMS,
  type BucketCategory,
  type BucketItem,
} from '@/lib/bucketList'
import Navbar from '@/components/Navbar'
import BucketBoard from '@/components/BucketBoard'

export const revalidate = 0

export default async function BucketListPage() {
  const supabase = await createClient()

  const { data: { user } } = await supabase.auth.getUser()
  if (!user) redirect('/login')

  const [{ data: profile }, cats, items, photos] = await Promise.all([
    supabase.from('profiles').select('*').eq('id', user.id).single(),
    supabase.from('bucket_categories').select('id, name, position').order('position'),
    supabase
      .from('bucket_items')
      .select('id, title, description, category_id, position, done, done_at, done_by')
      .order('position'),
    supabase.from('bucket_photos').select('item_id'),
  ])

  // Until the bucket list tables exist in Supabase, show the original list
  // as a preview; changes aren't saved in that mode.
  const previewMode = Boolean(cats.error || items.error)
  const categories = previewMode ? PREVIEW_CATEGORIES : ((cats.data ?? []) as BucketCategory[])
  const allItems = previewMode ? PREVIEW_ITEMS : ((items.data ?? []) as BucketItem[])

  const photoCounts: Record<string, number> = {}
  for (const p of photos.data ?? []) photoCounts[p.item_id] = (photoCounts[p.item_id] ?? 0) + 1

  const done = allItems.filter(i => i.done).length
  const pct = allItems.length ? Math.round((done / allItems.length) * 100) : 0

  return (
    <div className="ak-page">
      <Navbar profile={profile} />

      <main className="ak-container py-6 sm:py-8">
        <div className="mb-5">
          <h1 className="text-2xl font-semibold tracking-tight text-stone-950 dark:text-stone-100">Bucket List</h1>
          <p className="mt-1 text-sm text-stone-500 dark:text-stone-400">Everything we&apos;re doing before we graduate</p>
        </div>

        <div className="ak-card mb-6 p-4">
          <div className="mb-2 flex items-baseline justify-between text-sm">
            <span className="font-semibold text-stone-950 dark:text-stone-100">
              {done} of {allItems.length} done
            </span>
            <span className="tabular-nums text-stone-500 dark:text-stone-400">{pct}%</span>
          </div>
          <div className="h-2 overflow-hidden rounded-full bg-stone-200/80 dark:bg-stone-700/60">
            <div className="h-full rounded-full bg-teal-600 transition-all dark:bg-teal-500" style={{ width: `${pct}%` }} />
          </div>
        </div>

        {previewMode && (
          <div className="mb-6 rounded-2xl border border-amber-300/70 bg-amber-50/70 px-4 py-3 text-sm text-amber-900 dark:border-amber-500/30 dark:bg-amber-500/10 dark:text-amber-200">
            Preview: you can try dragging items around, but nothing is saved until the bucket list tables are set up in Supabase.
          </div>
        )}

        <BucketBoard
          initialCategories={categories}
          initialItems={allItems}
          photoCounts={photoCounts}
          previewMode={previewMode}
        />
      </main>
    </div>
  )
}
