import { redirect, notFound } from 'next/navigation'
import Link from 'next/link'
import { createClient } from '@/lib/supabase/server'
import {
  PHOTO_BUCKET,
  PREVIEW_CATEGORIES,
  PREVIEW_ITEMS,
  type BucketCategory,
  type BucketItem,
  type BucketPhoto,
} from '@/lib/bucketList'
import Navbar from '@/components/Navbar'
import BucketItemEditor, { type EditorPhoto } from '@/components/BucketItemEditor'

export const revalidate = 0

interface PageProps {
  params: Promise<{ id: string }>
}

export default async function BucketItemPage({ params }: PageProps) {
  const { id } = await params
  const supabase = await createClient()

  const { data: { user } } = await supabase.auth.getUser()
  if (!user) redirect('/login')

  const { data: profile } = await supabase.from('profiles').select('*').eq('id', user.id).single()

  const previewMode = id.startsWith('preview-')
  let item: BucketItem | undefined
  let categories: BucketCategory[] = PREVIEW_CATEGORIES
  let photos: EditorPhoto[] = []
  let doneByName: string | null = null

  if (previewMode) {
    item = PREVIEW_ITEMS.find(i => i.id === id)
  } else {
    const [{ data: itemRow }, { data: cats }, { data: photoRows }] = await Promise.all([
      supabase
        .from('bucket_items')
        .select('id, title, description, category_id, position, done, done_at, done_by')
        .eq('id', id)
        .maybeSingle(),
      supabase.from('bucket_categories').select('id, name, position').order('position'),
      supabase
        .from('bucket_photos')
        .select('id, item_id, path, uploaded_by, created_at, profiles(username)')
        .eq('item_id', id)
        .order('created_at'),
    ])
    item = (itemRow as BucketItem | null) ?? undefined
    categories = (cats ?? []) as BucketCategory[]

    if (item?.done_by) {
      const { data: doneBy } = await supabase.from('profiles').select('username').eq('id', item.done_by).maybeSingle()
      doneByName = doneBy?.username ?? null
    }

    const rows = (photoRows ?? []) as unknown as (BucketPhoto & { profiles: { username: string } | null })[]
    if (rows.length) {
      // Photos are private; give the page links that work for an hour.
      const { data: signed } = await supabase.storage.from(PHOTO_BUCKET).createSignedUrls(rows.map(r => r.path), 60 * 60)
      photos = rows.map((r, i) => ({
        id: r.id,
        path: r.path,
        url: signed?.[i]?.signedUrl ?? '',
        uploadedBy: r.uploaded_by,
        uploaderName: r.profiles?.username ?? null,
        createdAt: r.created_at,
      }))
    }
  }

  if (!item) notFound()

  return (
    <div className="ak-page">
      <Navbar profile={profile} />

      <main className="ak-container max-w-2xl py-6 sm:py-8">
        <Link href="/bucket-list" className="mb-4 inline-flex items-center gap-1 text-sm text-stone-500 transition-colors hover:text-stone-900 dark:text-stone-400 dark:hover:text-stone-100">
          <span aria-hidden>←</span> Bucket List
        </Link>

        {previewMode && (
          <div className="mb-5 rounded-2xl border border-amber-300/70 bg-amber-50/70 px-4 py-3 text-sm text-amber-900 dark:border-amber-500/30 dark:bg-amber-500/10 dark:text-amber-200">
            Preview: checking items off, writing about them and adding photos turn on once the bucket list is set up in Supabase.
          </div>
        )}

        <BucketItemEditor
          item={item}
          categories={categories}
          photos={photos}
          currentUserId={user.id}
          doneByName={doneByName}
          previewMode={previewMode}
        />
      </main>
    </div>
  )
}
