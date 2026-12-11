import { redirect } from 'next/navigation'
import { createClient } from '@/lib/supabase/server'
import { LEGS, TRIP, type TravelMode, type TripLeg } from '@/lib/seniorTrip'
import Navbar from '@/components/Navbar'

export const revalidate = 0

const DAY_MS = 24 * 60 * 60 * 1000

/** Parse YYYY-MM-DD as a plain calendar date (UTC midnight), no time zone drift. */
function day(iso: string): Date {
  const [y, m, d] = iso.split('-').map(Number)
  return new Date(Date.UTC(y, m - 1, d))
}

function fmt(iso: string, opts: Intl.DateTimeFormatOptions) {
  return day(iso).toLocaleDateString('en-US', { ...opts, timeZone: 'UTC' })
}

/** Today's calendar date in San Diego, as YYYY-MM-DD. */
function todayInSanDiego(): string {
  return new Intl.DateTimeFormat('en-CA', { timeZone: 'America/Los_Angeles' }).format(new Date())
}

const ACCENTS: Record<TripLeg['accent'], { dot: string; chip: string; bar: string; text: string }> = {
  orange: {
    dot: 'bg-orange-500',
    chip: 'border-orange-200 bg-orange-50 text-orange-900 dark:border-orange-500/30 dark:bg-orange-500/10 dark:text-orange-200',
    bar: 'bg-orange-500',
    text: 'text-orange-700 dark:text-orange-300',
  },
  rose: {
    dot: 'bg-rose-500',
    chip: 'border-rose-200 bg-rose-50 text-rose-900 dark:border-rose-500/30 dark:bg-rose-500/10 dark:text-rose-200',
    bar: 'bg-rose-500',
    text: 'text-rose-700 dark:text-rose-300',
  },
  amber: {
    dot: 'bg-amber-500',
    chip: 'border-amber-200 bg-amber-50 text-amber-900 dark:border-amber-500/30 dark:bg-amber-500/10 dark:text-amber-200',
    bar: 'bg-amber-500',
    text: 'text-amber-700 dark:text-amber-300',
  },
  emerald: {
    dot: 'bg-emerald-500',
    chip: 'border-emerald-200 bg-emerald-50 text-emerald-900 dark:border-emerald-500/30 dark:bg-emerald-500/10 dark:text-emerald-200',
    bar: 'bg-emerald-500',
    text: 'text-emerald-700 dark:text-emerald-300',
  },
  sky: {
    dot: 'bg-sky-500',
    chip: 'border-sky-200 bg-sky-50 text-sky-900 dark:border-sky-500/30 dark:bg-sky-500/10 dark:text-sky-200',
    bar: 'bg-sky-500',
    text: 'text-sky-700 dark:text-sky-300',
  },
}

const TRAVEL_ICON: Record<TravelMode, string> = { flight: '✈️', train: '🚄', car: '🚗' }

export default async function SeniorTripPage() {
  const supabase = await createClient()

  const { data: { user } } = await supabase.auth.getUser()
  if (!user) redirect('/login')

  const { data: profile } = await supabase.from('profiles').select('*').eq('id', user.id).single()

  const today = todayInSanDiego()
  const totalDays = Math.round((day(TRIP.end).getTime() - day(TRIP.start).getTime()) / DAY_MS) + 1
  const daysUntil = Math.round((day(TRIP.start).getTime() - day(today).getTime()) / DAY_MS)
  const dayOfTrip = -daysUntil + 1

  let status: { big: string; small: string }
  if (daysUntil > 0) status = { big: String(daysUntil), small: daysUntil === 1 ? 'day to go' : 'days to go' }
  else if (dayOfTrip <= totalDays) status = { big: `Day ${dayOfTrip}`, small: `of ${totalDays}` }
  else status = { big: '✓', small: 'Trip complete' }

  return (
    <div className="ak-page">
      <Navbar profile={profile} />

      <main className="ak-container py-6 sm:py-8">
        <div className="mb-5">
          <h1 className="text-2xl font-semibold tracking-tight text-stone-950 dark:text-stone-100">Senior Trip</h1>
          <p className="mt-1 text-sm text-stone-500 dark:text-stone-400">
            {TRIP.title} · {fmt(TRIP.start, { month: 'short', day: 'numeric' })} –{' '}
            {fmt(TRIP.end, { month: 'short', day: 'numeric', year: 'numeric' })}
          </p>
        </div>

        <div className="ak-card mb-8 p-5">
          <div className="flex flex-wrap items-end justify-between gap-4">
            <div>
              <div className="text-4xl font-semibold tracking-tight tabular-nums text-stone-950 dark:text-stone-50">{status.big}</div>
              <div className="mt-0.5 text-sm text-stone-500 dark:text-stone-400">{status.small}</div>
            </div>
            <div className="text-right text-sm text-stone-500 dark:text-stone-400">
              <div className="font-semibold text-stone-900 dark:text-stone-100">{totalDays} days</div>
              <div>{LEGS.length} stops · {new Set(LEGS.map(l => l.country)).size} countries</div>
            </div>
          </div>

          {/* Route: one segment per leg, sized by its number of days */}
          <div className="mt-5 flex h-2 overflow-hidden rounded-full">
            {LEGS.map(leg => (
              <div key={leg.name} className={ACCENTS[leg.accent].bar} style={{ flexGrow: leg.days.length }} title={leg.name} />
            ))}
          </div>
          <div className="mt-3 flex flex-wrap items-center gap-x-2 gap-y-2 text-sm">
            {LEGS.map((leg, i) => (
              <span key={leg.name} className="flex items-center gap-2">
                <a href={`#${leg.name.toLowerCase().replace(/\s+/g, '-')}`} className={`ak-badge border ${ACCENTS[leg.accent].chip}`}>
                  <span className="mr-1">{leg.flag}</span>
                  {leg.name}
                </a>
                {i < LEGS.length - 1 && <span className="text-stone-300 dark:text-stone-600">→</span>}
              </span>
            ))}
          </div>

          <p className="mt-4 text-sm leading-relaxed text-stone-600 dark:text-stone-400">{TRIP.summary}</p>
        </div>

        <div className="space-y-8">
          {LEGS.map(leg => {
            const accent = ACCENTS[leg.accent]
            const first = leg.days[0].date
            const last = leg.days[leg.days.length - 1].date
            return (
              <section key={leg.name} id={leg.name.toLowerCase().replace(/\s+/g, '-')} className="scroll-mt-32">
                <div className="mb-3 flex flex-wrap items-baseline justify-between gap-x-4 gap-y-1">
                  <h2 className="flex items-center gap-2 text-lg font-semibold tracking-tight text-stone-950 dark:text-stone-100">
                    <span>{leg.flag}</span>
                    {leg.name}
                    <span className="text-sm font-normal text-stone-400 dark:text-stone-500">{leg.country}</span>
                  </h2>
                  <span className="text-xs text-stone-500 dark:text-stone-400">
                    {fmt(first, { month: 'short', day: 'numeric' })} – {fmt(last, { month: 'short', day: 'numeric' })} ·{' '}
                    {leg.days.length} days
                  </span>
                </div>
                <p className="-mt-1 mb-3 text-sm text-stone-500 dark:text-stone-400">{leg.blurb}</p>

                <ol className="ak-card divide-y divide-stone-200/60 dark:divide-stone-700/50">
                  {leg.days.map(d => {
                    const isToday = d.date === today
                    return (
                      <li
                        key={d.date}
                        className={`flex gap-4 px-4 py-3.5 ${isToday ? 'bg-teal-50/70 dark:bg-teal-500/10' : ''}`}
                      >
                        <div className="w-12 shrink-0 text-center">
                          <div className="text-[11px] font-semibold uppercase tracking-wide text-stone-400 dark:text-stone-500">
                            {fmt(d.date, { weekday: 'short' })}
                          </div>
                          <div className="text-lg font-semibold leading-tight tabular-nums text-stone-950 dark:text-stone-100">
                            {fmt(d.date, { day: 'numeric' })}
                          </div>
                          <div className="text-[11px] text-stone-400 dark:text-stone-500">{fmt(d.date, { month: 'short' })}</div>
                        </div>

                        <div className="min-w-0 flex-1 text-sm leading-relaxed">
                          {isToday && (
                            <span className="ak-badge mb-1 bg-teal-600 text-white dark:bg-teal-500">Today</span>
                          )}
                          {d.travel && (
                            <div className={`mb-0.5 font-semibold ${accent.text}`}>
                              <span className="mr-1.5">{TRAVEL_ICON[d.travel.mode]}</span>
                              {d.travel.route}
                              {d.travel.note && (
                                <span className="font-normal text-stone-500 dark:text-stone-400"> ({d.travel.note})</span>
                              )}
                            </div>
                          )}
                          {(d.headline || d.plan) && (
                            <p className="text-stone-700 dark:text-stone-300">
                              {d.headline && (
                                <span className="font-semibold text-stone-950 dark:text-stone-100">{d.headline}: </span>
                              )}
                              {d.plan}
                            </p>
                          )}
                          <div className="mt-1 flex items-center gap-1.5 text-xs text-stone-400 dark:text-stone-500">
                            <span className={`h-1.5 w-1.5 rounded-full ${d.sleep === 'Plane' ? 'bg-stone-300 dark:bg-stone-600' : accent.dot}`} />
                            {d.sleep === 'Plane' ? 'Overnight on the plane' : `Sleep: ${d.sleep}`}
                          </div>
                        </div>
                      </li>
                    )
                  })}
                </ol>
              </section>
            )
          })}
        </div>
      </main>
    </div>
  )
}
