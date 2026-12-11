import { redirect } from 'next/navigation'
import { createClient } from '@/lib/supabase/server'
import { computeRatings, ELO_K, ELO_START, PREVIEW_GAMES, RAPM_LAMBDA, type HoopsGame } from '@/lib/hoops'
import Navbar from '@/components/Navbar'
import HoopsGameForm from '@/components/HoopsGameForm'
import HoopsDeleteGameButton from '@/components/HoopsDeleteGameButton'

export const revalidate = 0

function signed(n: number, digits = 0): string {
  const r = Number(n.toFixed(digits))
  if (r === 0) return (0).toFixed(digits)
  return `${r > 0 ? '+' : '−'}${Math.abs(r).toFixed(digits)}`
}

function tone(n: number): string {
  if (Math.abs(n) < 0.05) return 'text-stone-400 dark:text-stone-500'
  return n > 0 ? 'text-teal-700 dark:text-teal-400' : 'text-red-600 dark:text-red-400'
}

function Sparkline({ values }: { values: number[] }) {
  if (values.length < 2) return <span className="inline-block h-6 w-20" />
  const w = 80
  const h = 24
  const min = Math.min(...values, ELO_START)
  const max = Math.max(...values, ELO_START)
  const span = max - min || 1
  const pts = values.map((v, i) => `${(i / (values.length - 1)) * w},${h - ((v - min) / span) * (h - 4) - 2}`)
  const baseline = h - ((ELO_START - min) / span) * (h - 4) - 2
  const up = values[values.length - 1] >= ELO_START
  return (
    <svg width={w} height={h} viewBox={`0 0 ${w} ${h}`} className="overflow-visible" aria-hidden>
      <line x1={0} x2={w} y1={baseline} y2={baseline} className="stroke-stone-300 dark:stroke-stone-600" strokeDasharray="2 3" />
      <polyline
        points={pts.join(' ')}
        fill="none"
        strokeWidth={1.75}
        strokeLinejoin="round"
        strokeLinecap="round"
        className={up ? 'stroke-teal-600 dark:stroke-teal-400' : 'stroke-red-500 dark:stroke-red-400'}
      />
    </svg>
  )
}

export default async function HoopsPage() {
  const supabase = await createClient()

  const { data: { user } } = await supabase.auth.getUser()
  if (!user) redirect('/login')

  const [{ data: profile }, { data: gameRows, error: gamesError }] = await Promise.all([
    supabase.from('profiles').select('*').eq('id', user.id).single(),
    supabase.from('hoops_games').select('*'),
  ])

  // Until the hoops_games table is set up in Supabase, show the built-in
  // games so the page can be previewed; saving is paused in that mode.
  const previewMode = Boolean(gamesError)
  const games = previewMode ? PREVIEW_GAMES : ((gameRows ?? []) as HoopsGame[])
  const { players, results } = computeRatings(games)
  const log = [...results].reverse()

  return (
    <div className="ak-page">
      <Navbar profile={profile} />

      <main className="ak-container py-6 sm:py-8">
        <div className="mb-6">
          <h1 className="text-2xl font-semibold tracking-tight text-stone-950 dark:text-stone-100">Hoops</h1>
          <p className="mt-1 text-sm text-stone-500 dark:text-stone-400">
            Power rankings from every game we&apos;ve played, any teams
          </p>
        </div>

        {previewMode && (
          <div className="mb-6 rounded-2xl border border-amber-300/70 bg-amber-50/70 px-4 py-3 text-sm text-amber-900 dark:border-amber-500/30 dark:bg-amber-500/10 dark:text-amber-200">
            Preview: showing the first four games. Saving new games turns on once the games table is set up in Supabase.
          </div>
        )}

        <section className="mb-8">
          <p className="ak-section-label mb-3">Power rankings</p>
          <div className="ak-card overflow-x-auto">
            <table className="w-full min-w-[560px] text-sm">
              <thead>
                <tr className="border-b border-stone-200/70 text-left text-xs text-stone-400 dark:border-stone-700/60 dark:text-stone-500">
                  <th className="py-3 pl-4 pr-2 font-medium">#</th>
                  <th className="px-2 py-3 font-medium">Player</th>
                  <th className="px-2 py-3 text-right font-medium">Elo</th>
                  <th className="px-2 py-3 font-medium"><span className="sr-only">Trend</span></th>
                  <th className="px-2 py-3 text-right font-medium">W–L</th>
                  <th className="px-2 py-3 text-right font-medium">+/−</th>
                  <th className="py-3 pl-2 pr-4 text-right font-medium" title="Regularized adjusted plus-minus, points per game to 11">RAPM</th>
                </tr>
              </thead>
              <tbody>
                {players.map((p, i) => {
                  const unranked = p.games === 0
                  return (
                    <tr key={p.name} className="border-b border-stone-200/50 last:border-0 dark:border-stone-700/40">
                      <td className="py-3 pl-4 pr-2 tabular-nums text-stone-400 dark:text-stone-500">{unranked ? '–' : i + 1}</td>
                      <td className="px-2 py-3 font-semibold text-stone-950 dark:text-stone-100">{p.name}</td>
                      <td className="px-2 py-3 text-right tabular-nums">
                        <span className={`font-semibold ${unranked ? 'text-stone-400 dark:text-stone-500' : 'text-stone-950 dark:text-stone-100'}`}>
                          {Math.round(p.elo)}
                        </span>
                        {p.lastChange !== null && (
                          <span className={`ml-1.5 text-xs ${tone(p.lastChange)}`}>{signed(p.lastChange)}</span>
                        )}
                      </td>
                      <td className="px-2 py-3"><Sparkline values={p.history} /></td>
                      <td className="px-2 py-3 text-right tabular-nums text-stone-600 dark:text-stone-300">
                        {unranked ? <span className="text-stone-400 dark:text-stone-500">no games</span> : `${p.wins}–${p.losses}`}
                      </td>
                      <td className={`px-2 py-3 text-right tabular-nums ${unranked ? 'text-stone-400' : tone(p.pointDiff)}`}>
                        {unranked ? '–' : signed(p.pointDiff)}
                      </td>
                      <td className={`py-3 pl-2 pr-4 text-right font-medium tabular-nums ${unranked ? 'text-stone-400' : tone(p.rapm)}`}>
                        {unranked ? '–' : signed(p.rapm, 1)}
                      </td>
                    </tr>
                  )
                })}
              </tbody>
            </table>
          </div>
        </section>

        <section className="mb-8">
          <HoopsGameForm currentUserId={user.id} disabled={previewMode} />
        </section>

        <section className="mb-8">
          <p className="ak-section-label mb-3">Games ({results.length})</p>
          {log.length === 0 ? (
            <div className="ak-card p-8 text-center text-sm text-stone-400 dark:text-stone-500">No games yet.</div>
          ) : (
            <div className="ak-card divide-y divide-stone-200/60 dark:divide-stone-700/50">
              {log.map(({ game, deltaA, deltaB, expectedA }, i) => {
                const aWon = game.score_a > game.score_b
                const team = (names: string[], score: number, won: boolean, delta: number) => (
                  <div className="flex items-center justify-between gap-3">
                    <span className={won ? 'font-semibold text-stone-950 dark:text-stone-100' : 'text-stone-500 dark:text-stone-400'}>
                      {names.join(' & ')}
                    </span>
                    <span className="flex items-center gap-2 tabular-nums">
                      <span className={`text-xs ${tone(delta)}`}>{signed(delta)}</span>
                      <span className={`w-6 text-right ${won ? 'font-semibold text-stone-950 dark:text-stone-100' : 'text-stone-500 dark:text-stone-400'}`}>
                        {score}
                      </span>
                    </span>
                  </div>
                )
                return (
                  <div key={game.id} className="px-4 py-3 text-sm">
                    <div className="mb-1.5 flex items-center justify-between text-xs text-stone-400 dark:text-stone-500">
                      <span>
                        Game {results.length - i}
                        {!previewMode && ` · ${new Date(game.played_at).toLocaleDateString('en-US', { month: 'short', day: 'numeric' })}`}
                        {' · '}
                        winners had a {Math.round((aWon ? expectedA : 1 - expectedA) * 100)}% chance
                      </span>
                      {game.created_by === user.id && <HoopsDeleteGameButton gameId={game.id} />}
                    </div>
                    <div className="space-y-1">
                      {team(game.team_a, game.score_a, aWon, deltaA)}
                      {team(game.team_b, game.score_b, !aWon, deltaB)}
                    </div>
                  </div>
                )
              })}
            </div>
          )}
        </section>

        <section className="ak-card p-5 text-sm leading-relaxed text-stone-600 dark:text-stone-400">
          <h2 className="mb-2 font-semibold text-stone-900 dark:text-stone-100">How the numbers work</h2>
          <p className="mb-2">
            <span className="font-medium text-stone-800 dark:text-stone-200">Elo.</span> Everyone starts at {ELO_START}. A team&apos;s
            rating is its players&apos; average, which sets how likely it is to win. After the game, every player on the
            winning team gains the same amount and the losers lose it. Upsets and blowouts move ratings more; a heavy
            favorite winning moves them less (K = {ELO_K}, with FiveThirtyEight&apos;s margin-of-victory multiplier).
          </p>
          <p>
            <span className="font-medium text-stone-800 dark:text-stone-200">RAPM</span> (regularized adjusted plus-minus)
            estimates how many points per game to 11 a player adds to their team&apos;s margin compared with an average
            player in the group, after accounting for who they played with and against. It&apos;s a ridge regression over
            every game (λ = {RAPM_LAMBDA}), which pulls everyone toward 0 until there are enough games to say otherwise,
            so expect it to be jumpy early on. The NBA version works per possession; we only have final scores, so it
            works per game.
          </p>
        </section>
      </main>
    </div>
  )
}
