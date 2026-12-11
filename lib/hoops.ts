// Hoops ratings: Elo power rankings + RAPM (regularized adjusted plus-minus)
// for pickup games with any mix of teammates. Nothing is stored — every
// number is recomputed by replaying all games in the order they were played.

export const HOOPS_PLAYERS = ['Zubin', 'Sam', 'Alex', 'Pranav', 'Abhinav', 'Atherv'] as const

export interface HoopsGame {
  id: string
  team_a: string[]
  team_b: string[]
  score_a: number
  score_b: number
  played_at: string
  created_by: string | null
  created_at: string
}

// Shown until the hoops_games table exists in Supabase, so the page can be
// previewed. Once the table is set up, games come from the database instead.
const seed = (n: number, team_a: string[], team_b: string[], score_a: number, score_b: number): HoopsGame => {
  const at = new Date(Date.UTC(2026, 11, 1, 0, n)).toISOString()
  return { id: `preview-${n}`, team_a, team_b, score_a, score_b, played_at: at, created_by: null, created_at: at }
}
export const PREVIEW_GAMES: HoopsGame[] = [
  seed(1, ['Zubin', 'Alex'], ['Abhinav', 'Pranav'], 11, 6),
  seed(2, ['Zubin', 'Pranav'], ['Alex', 'Abhinav'], 11, 3),
  seed(3, ['Zubin', 'Abhinav'], ['Alex', 'Pranav'], 11, 7),
  seed(4, ['Zubin', 'Alex'], ['Abhinav', 'Pranav'], 11, 9),
]

// ── Elo ───────────────────────────────────────────────────────
// Team Elo: a team's rating is the average of its players' ratings, and
// every player on a team gets the same rating change.
//
//   expected(A) = 1 / (1 + 10^((R_B − R_A) / 400))
//   change      = K × movMultiplier × (actual − expected)
//
// The margin-of-victory multiplier is FiveThirtyEight's: bigger blowouts
// move ratings more, but wins by heavy favorites are damped so ratings
// don't run away (autocorrelation fix).
export const ELO_START = 1500
export const ELO_K = 32

function movMultiplier(margin: number, winnerEloEdge: number): number {
  return Math.log(Math.abs(margin) + 1) * (2.2 / (winnerEloEdge * 0.001 + 2.2))
}

export interface GameResult {
  game: HoopsGame
  /** Elo change for each player in this game (same for everyone on a team). */
  deltaA: number
  deltaB: number
  /** Chance team A was expected to win before the game. */
  expectedA: number
}

export interface PlayerRating {
  name: string
  elo: number
  games: number
  wins: number
  losses: number
  /** Total points scored minus allowed, summed over games. */
  pointDiff: number
  /** Elo change from this player's most recent game. */
  lastChange: number | null
  /** Elo after each of the player's games, oldest first (starts at ELO_START). */
  history: number[]
  /** Regularized adjusted plus-minus, in points per game to 11. */
  rapm: number
}

export function sortGames(games: HoopsGame[]): HoopsGame[] {
  return [...games].sort(
    (a, b) =>
      new Date(a.played_at).getTime() - new Date(b.played_at).getTime() ||
      new Date(a.created_at).getTime() - new Date(b.created_at).getTime(),
  )
}

export function computeElo(games: HoopsGame[]) {
  const ordered = sortGames(games)
  const names = new Set<string>(HOOPS_PLAYERS)
  for (const g of ordered) for (const p of [...g.team_a, ...g.team_b]) names.add(p)

  const stats = new Map<string, Omit<PlayerRating, 'rapm'>>()
  for (const name of names) {
    stats.set(name, { name, elo: ELO_START, games: 0, wins: 0, losses: 0, pointDiff: 0, lastChange: null, history: [ELO_START] })
  }

  const avg = (team: string[]) => team.reduce((s, p) => s + stats.get(p)!.elo, 0) / team.length

  const results: GameResult[] = []
  for (const game of ordered) {
    const ra = avg(game.team_a)
    const rb = avg(game.team_b)
    const expectedA = 1 / (1 + Math.pow(10, (rb - ra) / 400))
    const aWon = game.score_a > game.score_b
    const margin = game.score_a - game.score_b
    const winnerEdge = aWon ? ra - rb : rb - ra
    const deltaA = ELO_K * movMultiplier(margin, winnerEdge) * ((aWon ? 1 : 0) - expectedA)
    const deltaB = -deltaA

    for (const [team, delta, won, diff] of [
      [game.team_a, deltaA, aWon, margin],
      [game.team_b, deltaB, !aWon, -margin],
    ] as const) {
      for (const p of team) {
        const s = stats.get(p)!
        s.elo += delta
        s.games += 1
        if (won) s.wins += 1
        else s.losses += 1
        s.pointDiff += diff
        s.lastChange = delta
        s.history.push(s.elo)
      }
    }
    results.push({ game, deltaA, deltaB, expectedA })
  }

  return { stats, results }
}

// ── RAPM ──────────────────────────────────────────────────────
// Adapted from NBA adjusted plus-minus (see roycewebb.com, "Adjusted
// Plus-Minus Explained"). The NBA version has one row per possession; we
// only know final scores, so each game is one row:
//
//   x[p] = +1 if p played on team A, −1 if on team B, 0 if they sat out
//   y    = (score_a − score_b) scaled to a game to 11
//
// Ordinary least squares would chase noise (and can't separate players who
// always team up), so we use ridge regression, which pulls everyone toward
// 0 (average) until the data says otherwise:
//
//   β = (XᵀX + λI)⁻¹ Xᵀy
//
// β[p] ≈ how many points per game to 11 a player adds to their team's
// margin compared with an average player from the group, after accounting
// for who they played with and against. The NBA picks λ by cross-validation;
// with only a handful of games that's meaningless, so λ is fixed.
export const RAPM_LAMBDA = 2

function solve(a: number[][], b: number[]): number[] {
  // Gaussian elimination with partial pivoting. A is symmetric positive
  // definite here (ridge), so this always succeeds.
  const n = b.length
  const m = a.map((row, i) => [...row, b[i]])
  for (let col = 0; col < n; col++) {
    let pivot = col
    for (let r = col + 1; r < n; r++) if (Math.abs(m[r][col]) > Math.abs(m[pivot][col])) pivot = r
    ;[m[col], m[pivot]] = [m[pivot], m[col]]
    for (let r = 0; r < n; r++) {
      if (r === col) continue
      const f = m[r][col] / m[col][col]
      for (let c = col; c <= n; c++) m[r][c] -= f * m[col][c]
    }
  }
  return m.map((row, i) => row[n] / row[i])
}

export function computeRapm(games: HoopsGame[], players: string[], lambda = RAPM_LAMBDA): Map<string, number> {
  const idx = new Map(players.map((p, i) => [p, i]))
  const n = players.length
  const xtx = Array.from({ length: n }, () => new Array<number>(n).fill(0))
  const xty = new Array<number>(n).fill(0)

  for (const g of games) {
    const row = new Array<number>(n).fill(0)
    for (const p of g.team_a) row[idx.get(p)!] = 1
    for (const p of g.team_b) row[idx.get(p)!] = -1
    const target = Math.max(g.score_a, g.score_b)
    const y = ((g.score_a - g.score_b) * 11) / target
    for (let i = 0; i < n; i++) {
      if (!row[i]) continue
      xty[i] += row[i] * y
      for (let j = 0; j < n; j++) xtx[i][j] += row[i] * row[j]
    }
  }
  for (let i = 0; i < n; i++) xtx[i][i] += lambda

  const beta = solve(xtx, xty)
  return new Map(players.map((p, i) => [p, beta[i]]))
}

export function computeRatings(games: HoopsGame[]) {
  const { stats, results } = computeElo(games)
  const names = [...stats.keys()]
  const rapm = computeRapm(games, names)
  const players: PlayerRating[] = names
    .map(name => ({ ...stats.get(name)!, rapm: rapm.get(name) ?? 0 }))
    .sort((a, b) => {
      // Players with games first, by Elo; players without games last.
      if ((a.games === 0) !== (b.games === 0)) return a.games === 0 ? 1 : -1
      return b.elo - a.elo
    })
  return { players, results }
}
