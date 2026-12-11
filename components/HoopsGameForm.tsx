'use client'

import { useState } from 'react'
import { useRouter } from 'next/navigation'
import { createClient } from '@/lib/supabase/client'
import { HOOPS_PLAYERS } from '@/lib/hoops'

type Side = 'a' | 'b' | null

function todayLocal(): string {
  const d = new Date()
  const pad = (n: number) => String(n).padStart(2, '0')
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`
}

export default function HoopsGameForm({ currentUserId, disabled = false }: { currentUserId: string; disabled?: boolean }) {
  const router = useRouter()
  const supabase = createClient()

  const [sides, setSides] = useState<Record<string, Side>>({})
  const [scoreA, setScoreA] = useState('')
  const [scoreB, setScoreB] = useState('')
  const [date, setDate] = useState(todayLocal)
  const [loading, setLoading] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const [saved, setSaved] = useState(false)

  const teamA = HOOPS_PLAYERS.filter(p => sides[p] === 'a')
  const teamB = HOOPS_PLAYERS.filter(p => sides[p] === 'b')
  const a = Number(scoreA)
  const b = Number(scoreB)
  const scoresValid = scoreA !== '' && scoreB !== '' && Number.isInteger(a) && Number.isInteger(b) && a >= 0 && b >= 0 && a !== b
  const canSubmit = !disabled && teamA.length > 0 && teamB.length > 0 && scoresValid && !loading

  function toggle(player: string, side: 'a' | 'b') {
    setSaved(false)
    setSides(prev => ({ ...prev, [player]: prev[player] === side ? null : side }))
  }

  async function handleSubmit(e: React.FormEvent) {
    e.preventDefault()
    if (!canSubmit) return
    setLoading(true)
    setError(null)

    // Use the chosen day, at the current time of day, so games logged on
    // the same day keep the order they were entered in.
    const now = new Date()
    const [y, m, d] = date.split('-').map(Number)
    const playedAt = new Date(y, m - 1, d, now.getHours(), now.getMinutes(), now.getSeconds())

    const { error: err } = await supabase.from('hoops_games').insert({
      team_a: teamA,
      team_b: teamB,
      score_a: a,
      score_b: b,
      played_at: playedAt.toISOString(),
      created_by: currentUserId,
    })

    setLoading(false)
    if (err) {
      setError(err.message)
      return
    }
    setSides({})
    setScoreA('')
    setScoreB('')
    setSaved(true)
    router.refresh()
  }

  const teamBox = (side: 'a' | 'b', label: string, score: string, setScore: (v: string) => void) => (
    <div className="rounded-xl border border-stone-200/80 bg-white/50 p-3 dark:border-stone-700/60 dark:bg-stone-900/30">
      <div className="mb-2 flex items-center justify-between gap-2">
        <span className="ak-section-label">{label}</span>
        <input
          type="number"
          inputMode="numeric"
          min={0}
          value={score}
          onChange={e => { setSaved(false); setScore(e.target.value) }}
          placeholder="Score"
          aria-label={`${label} score`}
          className="ak-field w-20 py-1.5 text-center font-semibold"
        />
      </div>
      <div className="flex flex-wrap gap-1.5">
        {HOOPS_PLAYERS.map(p => {
          const selected = sides[p] === side
          const taken = sides[p] != null && !selected
          return (
            <button
              key={p}
              type="button"
              onClick={() => toggle(p, side)}
              disabled={taken}
              className={`rounded-full px-3 py-1.5 text-sm font-medium transition-colors ${
                selected
                  ? 'bg-teal-700 text-white dark:bg-teal-600'
                  : taken
                    ? 'cursor-not-allowed text-stone-300 line-through dark:text-stone-600'
                    : 'border border-stone-200 bg-white text-stone-600 hover:border-stone-300 hover:text-stone-900 dark:border-stone-600/60 dark:bg-stone-800/50 dark:text-stone-300 dark:hover:text-stone-100'
              }`}
            >
              {p}
            </button>
          )
        })}
      </div>
    </div>
  )

  return (
    <form onSubmit={handleSubmit} className="ak-card p-5">
      <h2 className="mb-1 font-semibold text-stone-900 dark:text-stone-100">Log a game</h2>
      <p className="mb-4 text-sm text-stone-500 dark:text-stone-400">Pick who played on each team and the final score.</p>

      <div className="grid gap-3 sm:grid-cols-2">
        {teamBox('a', 'Team 1', scoreA, setScoreA)}
        {teamBox('b', 'Team 2', scoreB, setScoreB)}
      </div>

      <div className="mt-4 flex flex-wrap items-center justify-between gap-3">
        <label className="flex items-center gap-2 text-sm text-stone-500 dark:text-stone-400">
          Played on
          <input
            type="date"
            value={date}
            max={todayLocal()}
            onChange={e => setDate(e.target.value)}
            className="ak-field w-auto py-1.5"
          />
        </label>
        <button type="submit" disabled={!canSubmit} className="ak-button-primary">
          {disabled ? 'Saving paused' : loading ? 'Saving…' : 'Save game'}
        </button>
      </div>

      {scoreA !== '' && scoreB !== '' && a === b && (
        <p className="mt-2 text-xs text-red-600 dark:text-red-400">Games can&apos;t end in a tie.</p>
      )}
      {error && <p className="mt-2 text-xs text-red-600 dark:text-red-400">{error}</p>}
      {saved && <p className="mt-2 text-xs text-teal-700 dark:text-teal-400">Game saved. Rankings updated.</p>}
    </form>
  )
}
