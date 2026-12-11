'use client'

import { useState } from 'react'
import { useRouter } from 'next/navigation'
import { createClient } from '@/lib/supabase/client'

export default function HoopsDeleteGameButton({ gameId }: { gameId: string }) {
  const router = useRouter()
  const [busy, setBusy] = useState(false)

  async function handleDelete() {
    if (!confirm('Delete this game? Everyone’s ratings will be recalculated without it.')) return
    setBusy(true)
    const { data, error } = await createClient().from('hoops_games').delete().eq('id', gameId).select('id')
    setBusy(false)
    if (error) alert(error.message)
    else if (!data?.length) alert('That game couldn’t be deleted. The database may need the latest supabase/hoops.sql.')
    else router.refresh()
  }

  return (
    <button
      onClick={handleDelete}
      disabled={busy}
      className="text-xs text-stone-400 transition-colors hover:text-red-600 disabled:opacity-50 dark:text-stone-500 dark:hover:text-red-400"
    >
      {busy ? 'Deleting…' : 'Delete'}
    </button>
  )
}
