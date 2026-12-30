import type { Bet, Sell } from './types'

// The same rules as resolve_market in supabase/schema.sql: the pot is what was bet
// minus what sellers already received, and it is split by the shares still held.

export interface Holding {
  userId: string
  username: string
  shares: number
}

export function pot(bets: Bet[], sells: Sell[]): number {
  return bets.reduce((sum, b) => sum + b.amount, 0) - sells.reduce((sum, s) => sum + s.proceeds, 0)
}

/** Everyone still holding shares of an option. One point bet is one share. */
export function holdings(bets: Bet[], sells: Sell[], option: string): Holding[] {
  const byUser = new Map<string, Holding>()
  for (const b of bets) {
    if (b.option !== option) continue
    const holding = byUser.get(b.user_id) ?? { userId: b.user_id, username: b.profiles?.username ?? 'unknown', shares: 0 }
    holding.shares += b.amount
    byUser.set(b.user_id, holding)
  }
  for (const s of sells) {
    const holding = byUser.get(s.user_id)
    if (s.option === option && holding) holding.shares -= s.shares
  }
  return [...byUser.values()].filter(h => h.shares > 0)
}

/**
 * Splits the pot by shares held. Everyone gets their whole points, and the leftover
 * points go to the largest remainders, so the payouts always add up to the pot.
 */
export function payouts(bets: Bet[], sells: Sell[], winner: string): (Holding & { payout: number })[] {
  const held = holdings(bets, sells, winner)
  const winningShares = held.reduce((sum, h) => sum + h.shares, 0)
  const total = pot(bets, sells)
  const split = held.map(h => ({
    ...h,
    payout: Math.floor((total * h.shares) / winningShares),
    remainder: (total * h.shares) % winningShares,
  }))
  const leftover = total - split.reduce((sum, h) => sum + h.payout, 0)
  return split
    .sort((a, b) => b.remainder - a.remainder || (a.userId < b.userId ? -1 : 1))
    .map(({ userId, username, shares, payout }, place) => ({
      userId,
      username,
      shares,
      payout: payout + (place < leftover ? 1 : 0),
    }))
}

/** What a player collects in total if they add this bet, it wins, and nobody bets or sells after it. */
export function estimatePayout(bets: Bet[], sells: Sell[], bet: Pick<Bet, 'user_id' | 'option' | 'amount'>): number {
  const after = [...bets, { ...bet, id: '', market_id: '', created_at: '' }]
  return payouts(after, sells, bet.option).find(h => h.userId === bet.user_id)?.payout ?? 0
}
