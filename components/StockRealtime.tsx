'use client'

import { useEffect, useRef } from 'react'
import { useRouter } from 'next/navigation'
import { createClient } from '@/lib/supabase/client'

// Refresh balances, holdings and prices together on every page with a navbar.
export default function StockRealtime() {
  const router = useRouter()
  const timer = useRef<ReturnType<typeof setTimeout> | null>(null)

  useEffect(() => {
    const supabase = createClient()

    const scheduleRefresh = () => {
      if (timer.current) clearTimeout(timer.current)
      timer.current = setTimeout(() => router.refresh(), 350)
    }

    const channel = supabase
      .channel('stocks-realtime-all')
      .on(
        'postgres_changes',
        { event: '*', schema: 'public', table: 'stock_trades' },
        scheduleRefresh
      )
      .on(
        'postgres_changes',
        { event: '*', schema: 'public', table: 'stock_events' },
        scheduleRefresh
      )
      .on(
        'postgres_changes',
        // stocks PK is `id`, not `stock_id`
        { event: 'UPDATE', schema: 'public', table: 'stocks' },
        scheduleRefresh
      )
      .on('postgres_changes', { event: '*', schema: 'public', table: 'markets' }, scheduleRefresh)
      .subscribe(status => { if (status === 'SUBSCRIBED') scheduleRefresh() })

    // Recover missed websocket messages and stale tabs without requiring a reload.
    const refreshVisible = () => {
      if (document.visibilityState === 'visible') scheduleRefresh()
    }
    const poll = setInterval(refreshVisible, 30_000)
    window.addEventListener('focus', refreshVisible)
    document.addEventListener('visibilitychange', refreshVisible)

    return () => {
      clearInterval(poll)
      window.removeEventListener('focus', refreshVisible)
      document.removeEventListener('visibilitychange', refreshVisible)
      if (timer.current) clearTimeout(timer.current)
      supabase.removeChannel(channel)
    }
  }, [router])

  return null
}
