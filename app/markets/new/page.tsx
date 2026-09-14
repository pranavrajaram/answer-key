'use client'

import { useState, useCallback } from 'react'
import { useRouter } from 'next/navigation'
import Link from 'next/link'
import { createClient } from '@/lib/supabase/client'
import { probsToQValues } from '@/lib/lmsr'
import ThemeSwitcher from '@/components/ThemeSwitcher'

interface OptionRow {
  label: string
  pct: number
}

function equalSplit(n: number): number[] {
  const base = Math.floor(100 / n)
  const rem = 100 - base * n
  return Array.from({ length: n }, (_, i) => (i === 0 ? base + rem : base))
}

export default function NewMarketPage() {
  const router = useRouter()
  const supabase = createClient()

  const [question, setQuestion] = useState('')
  const [rows, setRows] = useState<OptionRow[]>([
    { label: 'Yes', pct: 50 },
    { label: 'No', pct: 50 },
  ])
  const [pctDrafts, setPctDrafts] = useState<string[]>(['50', '50'])
  /** yyyy-MM-dd and HH:mm — combined for submit as local datetime */
  const [closeDate, setCloseDate] = useState('')
  const [closeTime, setCloseTime] = useState('18:00')
  const [loading, setLoading] = useState(false)
  const [error, setError] = useState<string | null>(null)

  const total = rows.reduce((s, r) => s + r.pct, 0)
  const totalOk = total === 100

  const setRowsWithDrafts = useCallback((nextRows: OptionRow[]) => {
    setRows(nextRows)
    setPctDrafts(nextRows.map(row => String(row.pct)))
  }, [])

  function addOption() {
    if (rows.length >= 6) return
    const n = rows.length + 1
    const splits = equalSplit(n)
    const nextRows = [...rows, { label: '', pct: 0 }].map((r, i) => ({ ...r, pct: splits[i] }))
    setRowsWithDrafts(nextRows)
  }

  function removeOption(i: number) {
    if (rows.length <= 2) return
    const next = rows.filter((_, idx) => idx !== i)
    const splits = equalSplit(next.length)
    setRowsWithDrafts(next.map((r, idx) => ({ ...r, pct: splits[idx] })))
  }

  function updateLabel(i: number, value: string) {
    setRows(prev => prev.map((r, idx) => (idx === i ? { ...r, label: value } : r)))
  }

  function updatePctDraft(i: number, raw: string) {
    if (!/^\d{0,3}$/.test(raw)) return
    setPctDrafts(prev => prev.map((draft, idx) => (idx === i ? raw : draft)))
  }

  function commitPctDraft(i: number) {
    const raw = pctDrafts[i]?.trim() ?? ''
    const previousValue = rows[i]?.pct ?? 1
    if (!raw) {
      setPctDrafts(prev => prev.map((draft, idx) => (idx === i ? String(previousValue) : draft)))
      return
    }

    const parsed = Number.parseInt(raw, 10)
    if (Number.isNaN(parsed)) {
      setPctDrafts(prev => prev.map((draft, idx) => (idx === i ? String(previousValue) : draft)))
      return
    }

    const normalized = Math.max(1, Math.min(99, parsed))
    setRows(prev => prev.map((row, idx) => (idx === i ? { ...row, pct: normalized } : row)))
    setPctDrafts(prev => prev.map((draft, idx) => (idx === i ? String(normalized) : draft)))
  }

  function redistribute() {
    const splits = equalSplit(rows.length)
    setRowsWithDrafts(rows.map((r, i) => ({ ...r, pct: splits[i] })))
  }

  async function handleSubmit(e: React.FormEvent) {
    e.preventDefault()
    setError(null)

    const cleaned = rows.map(r => ({ ...r, label: r.label.trim() })).filter(r => r.label)
    if (cleaned.length < 2) { setError('Need at least 2 options'); return }
    if (new Set(cleaned.map(r => r.label)).size !== cleaned.length) { setError('Options must be unique'); return }
    if (!totalOk) { setError('Percentages must add up to exactly 100'); return }
    if (!closeDate || !closeTime) {
      setError('Choose a closing date and time')
      return
    }


    setLoading(true)
    const { data: { user } } = await supabase.auth.getUser()
    if (!user) { router.push('/login'); return }

    const probs = cleaned.map(r => r.pct / 100)
    const qValues = probsToQValues(probs, 100)

    const { data, error: insertError } = await supabase
      .from('markets')
      .insert({
        question: question.trim(),
        creator_id: user.id,
        options: cleaned.map(r => r.label),
        q_values: qValues,
        b: 100,
        closes_at: new Date(`${closeDate}T${closeTime}`).toISOString(),
      })
      .select('id')
      .single()

    if (insertError) {
      setError(insertError.message)
      setLoading(false)
      return
    }

    router.push(`/markets/${data.id}`)
  }


  return (
    <div className="ak-page">
      <header className="border-b border-stone-200/70 bg-[var(--ak-bg)] dark:border-stone-700/60">
        <div className="ak-container flex h-16 items-center justify-between gap-3">
          <div className="flex min-w-0 items-center gap-3">
            <Link href="/" className="text-sm text-stone-400 transition-colors hover:text-stone-800 dark:hover:text-stone-200">
              ← Dashboard
            </Link>
            <span className="text-stone-300 dark:text-stone-600">/</span>
            <span className="text-sm font-medium text-stone-700 dark:text-stone-300">New market</span>
          </div>
          <ThemeSwitcher compact />
        </div>
      </header>

      <main className="mx-auto w-full max-w-lg px-4 py-8 sm:py-10">
        <h1 className="mb-2 text-2xl font-semibold tracking-tight text-stone-950 dark:text-stone-100">Create a market</h1>
        <p className="mb-6 text-sm leading-relaxed text-stone-500 dark:text-stone-400">
          Set a clear question, choose the possible outcomes, and seed the starting odds.
        </p>

        <p className="mb-4 text-sm text-stone-500">Winning shares pay 1 point each. Losing shares pay 0. If cancelled, remaining shares settle at equal outcome prices, which can be less than their purchase cost.</p>
        <form onSubmit={handleSubmit} className="space-y-6">
          <div className="ak-card space-y-5 p-4 sm:p-6">

            {/* Question */}
            <div>
              <label className="mb-1.5 block text-sm font-semibold text-stone-700 dark:text-stone-300">
                Question
              </label>
              <input
                type="text"
                value={question}
                onChange={e => setQuestion(e.target.value)}
                placeholder="Will it rain in SF this weekend?"
                required
                maxLength={200}
                className="ak-field"
              />
            </div>

            {/* Options + probabilities */}
            <div>
              <div className="flex items-center justify-between mb-1.5">
                <label className="text-sm font-semibold text-stone-700 dark:text-stone-300">Options & starting odds</label>
                <button
                  type="button"
                  onClick={redistribute}
                  className="text-xs text-stone-400 transition-colors hover:text-stone-700 dark:hover:text-stone-200"
                >
                  Reset to equal
                </button>
              </div>

              <div className="space-y-2">
                {rows.map((row, i) => (
                  <div key={i} className="flex gap-2 items-center">
                    <input
                      type="text"
                      value={row.label}
                      onChange={e => updateLabel(i, e.target.value)}
                      placeholder={`Option ${i + 1}`}
                      required
                      maxLength={80}
                      className="ak-field flex-1"
                    />
                    <div className="relative w-20">
                      {(() => {
                        const draft = pctDrafts[i] ?? String(row.pct)
                        const parsedDraft = draft === '' ? null : Number.parseInt(draft, 10)
                        const hasDraftError = parsedDraft !== null && (Number.isNaN(parsedDraft) || parsedDraft < 1 || parsedDraft > 99)

                        return (
                      <input
                        type="text"
                        inputMode="numeric"
                        pattern="[0-9]*"
                        value={draft}
                        onChange={e => updatePctDraft(i, e.target.value)}
                        onBlur={() => commitPctDraft(i)}
                        onKeyDown={e => {
                          if (e.key === 'Enter') {
                            e.preventDefault()
                            commitPctDraft(i)
                            e.currentTarget.blur()
                          }
                        }}
                        aria-label={`Starting odds for option ${i + 1}`}
                        className={`w-full rounded-xl border px-3 py-2 pr-6 text-right text-sm tabular-nums focus:border-teal-600 focus:outline-none focus:ring-4 focus:ring-teal-600/10 dark:focus:border-teal-400 dark:focus:ring-teal-500/15 ${
                          hasDraftError
                            ? 'border-red-300 bg-red-50 dark:border-red-500/50 dark:bg-red-950/30'
                            : totalOk
                              ? 'border-stone-300/80 bg-white/90 dark:border-stone-600/70 dark:bg-stone-900/75 dark:text-stone-100'
                              : 'border-amber-300 bg-amber-50 dark:border-amber-600/50 dark:bg-amber-950/25'
                        }`}
                      />
                        )
                      })()}
                      <span className="absolute right-2 top-1/2 -translate-y-1/2 text-xs text-stone-400 dark:text-stone-500">
                        %
                      </span>
                    </div>
                    {rows.length > 2 && (
                      <button
                        type="button"
                        onClick={() => removeOption(i)}
                        className="px-1 text-sm text-stone-300 transition-colors hover:text-red-400 dark:text-stone-600 dark:hover:text-red-400"
                      >
                        ✕
                      </button>
                    )}
                  </div>
                ))}
              </div>

              {/* Total indicator */}
              <div className={`mt-2 flex items-center justify-end gap-1 text-xs ${totalOk ? 'text-teal-600 dark:text-teal-400' : 'text-amber-600 dark:text-amber-400'}`}>
                <span>Total: <span className="font-semibold tabular-nums">{total}%</span></span>
                {totalOk && <span>✓</span>}
                {!totalOk && <span>— must equal 100%</span>}
              </div>
              <p className="mt-1 text-xs text-stone-500 dark:text-stone-400">
                Edit percentages freely, then click away or press Enter to apply. Each option must be between 1% and 99%.
              </p>

              {rows.length < 6 && (
                <button
                  type="button"
                  onClick={addOption}
                  className="ak-link mt-3 text-sm font-semibold"
                >
                  + Add option
                </button>
              )}
            </div>

            {/* Closing date + time — separate native pickers look cleaner than one datetime-local control */}
            <div className="space-y-3">
              <label id="closes-at-label" className="block text-sm font-semibold text-stone-700 dark:text-stone-300">
                Closes at
              </label>
              <div
                role="group"
                aria-labelledby="closes-at-label"
                className="grid grid-cols-1 gap-3 rounded-2xl border border-stone-200/90 bg-stone-50/70 p-3 dark:border-stone-700/60 dark:bg-stone-900/35 sm:grid-cols-2"
              >
                <div className="space-y-1.5">
                  <span className="ak-section-label block">
                    Date
                  </span>
                  <div className="relative">
                    <span className="pointer-events-none absolute left-3 top-1/2 -translate-y-1/2 text-teal-700/80 dark:text-teal-400/90">
                      <svg aria-hidden="true" viewBox="0 0 20 20" fill="none" className="h-4 w-4">
                        <rect x="3" y="4" width="14" height="13" rx="2" stroke="currentColor" strokeWidth="1.5" />
                        <path d="M6.5 2.8v2.5M13.5 2.8v2.5M3.5 8h13" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" />
                      </svg>
                    </span>
                    <input
                      type="date"
                      value={closeDate}
                      onChange={e => setCloseDate(e.target.value)}
                      min={(() => {
                        const d = new Date()
                        const y = d.getFullYear()
                        const m = String(d.getMonth() + 1).padStart(2, '0')
                        const day = String(d.getDate()).padStart(2, '0')
                        return `${y}-${m}-${day}`
                      })()}
                      required
                      aria-describedby="closes-at-help"
                      className="w-full appearance-none rounded-xl border border-stone-200 bg-white py-2.5 pl-10 pr-3 text-sm text-stone-900 transition hover:border-teal-300/60 focus:border-teal-600 focus:outline-none focus:ring-4 focus:ring-teal-600/10 dark:border-stone-600 dark:bg-stone-900/80 dark:text-stone-100 dark:hover:border-teal-500/50 dark:focus:border-teal-400 dark:focus:ring-teal-500/15"
                    />
                  </div>
                </div>
                <div className="space-y-1.5">
                  <span className="ak-section-label block">
                    Time
                  </span>
                  <div className="relative">
                    <span className="pointer-events-none absolute left-3 top-1/2 -translate-y-1/2 text-teal-700/80 dark:text-teal-400/90">
                      <svg aria-hidden="true" viewBox="0 0 20 20" fill="none" className="h-4 w-4">
                        <circle cx="10" cy="10" r="7" stroke="currentColor" strokeWidth="1.5" />
                        <path d="M10 6.2V10l3 2" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" />
                      </svg>
                    </span>
                    <input
                      type="time"
                      value={closeTime}
                      onChange={e => setCloseTime(e.target.value)}
                      required
                      aria-describedby="closes-at-help"
                      className="w-full rounded-xl border border-stone-200 bg-white py-2.5 pl-10 pr-3 text-sm text-stone-900 transition hover:border-teal-300/60 focus:border-teal-600 focus:outline-none focus:ring-4 focus:ring-teal-600/10 dark:border-stone-600 dark:bg-stone-900/80 dark:text-stone-100 dark:hover:border-teal-500/50 dark:focus:border-teal-400 dark:focus:ring-teal-500/15"
                    />
                  </div>
                </div>
              </div>
              <p id="closes-at-help" className="text-xs text-stone-500 dark:text-stone-400">
                Deadline for new bets. Uses your device&apos;s local date and time.
              </p>
            </div>
          </div>

          {error && (
            <p className="rounded-xl border border-red-200 bg-red-50 px-4 py-2 text-sm text-red-600 dark:border-red-500/40 dark:bg-red-950/30 dark:text-red-400">
              {error}
            </p>
          )}

          <div className="flex gap-3">
            <Link
              href="/"
              className="ak-button-secondary flex-1 py-2.5 text-center"
            >
              Cancel
            </Link>
            <button
              type="submit"
              disabled={loading || !totalOk}
              className="ak-button-primary flex-1 py-2.5"
            >
              {loading ? 'Creating…' : 'Create market'}
            </button>
          </div>
        </form>
      </main>
    </div>
  )
}
