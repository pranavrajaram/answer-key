import type { Bet, Market, PredictionSale } from './types'
import { lmsrProb } from './lmsr'

export function predictionPositions(market: Market, bets: Bet[], sells: PredictionSale[]) {
  const byUser = new Map<string, number[]>()
  for (const trade of [...bets, ...sells]) {
    const index = market.options.indexOf(trade.option)
    if (index < 0 || trade.market_id !== market.id) continue
    const shares = byUser.get(trade.user_id) ?? market.options.map(() => 0)
    shares[index] += 'amount' in trade ? trade.shares ?? trade.amount : -trade.shares
    byUser.set(trade.user_id, shares)
  }
  return byUser
}

export function predictionPayouts(market: Market, bets: Bet[], sells: PredictionSale[], option: string) {
  bets = bets.filter(b => b.market_id === market.id)
  sells = sells.filter(s => s.market_id === market.id)
  const positions = predictionPositions(market, bets, sells)
  const index = market.options.indexOf(option)
  const pool = Math.max(0, bets.reduce((sum, b) => sum + b.amount, 0) - sells.reduce((sum, s) => sum + s.proceeds, 0))
  const winning = [...positions.values()].reduce((sum, p) => sum + Math.max(0, p[index] ?? 0), 0)
  return [...positions].map(([userId, shares]) => ({
    userId,
    payout: market.accounting_version === 2 ? Math.max(0, shares[index] ?? 0)
      : winning > 0 ? Math.floor(pool * Math.max(0, shares[index] ?? 0) / winning) : 0,
  })).filter(p => p.payout > 0)
}

// Legacy pools have no reliable historical prices. Start their valuation at migration.
export function predictionValues(markets: Market[], bets: Bet[], sells: PredictionSale[], at = Infinity): Record<string, number> {
  const values: Record<string, number> = {}
  for (const market of markets) {
    if (Date.parse(market.created_at) > at || Date.parse(market.valuation_started_at) > at) continue
    if (market.cancelled_at && Date.parse(market.cancelled_at) <= at) continue
    if (market.resolved_option && (!market.resolved_at || Date.parse(market.resolved_at) <= at)) continue
    const buys = bets.filter(b => b.market_id === market.id && Date.parse(b.created_at) <= at)
    const sales = sells.filter(s => s.market_id === market.id && Date.parse(s.created_at) <= at)
    const positions = predictionPositions(market, buys, sales)
    let q = market.q_values
    if (Number.isFinite(at) && market.accounting_version === 2) {
      const latest = [...buys, ...sales].filter(t => t.q_after).sort((a, b) => Date.parse(b.created_at) - Date.parse(a.created_at) || b.created_at.localeCompare(a.created_at))[0]
      if (latest?.q_after) q = latest.q_after
    }
    if (market.accounting_version === 2) {
      for (const [userId, shares] of positions) {
        values[userId] = (values[userId] ?? 0) + shares.reduce((sum, n, i) => sum + Math.max(0, n) * lmsrProb(q, i, market.b), 0)
      }
    } else {
      // Expected pooled payout, not the price at which a frozen legacy claim can be sold.
      market.options.forEach((option, index) => {
        for (const payout of predictionPayouts(market, buys, sales, option)) {
          values[payout.userId] = (values[payout.userId] ?? 0) + payout.payout * lmsrProb(q, index, market.b)
        }
      })
    }
  }
  return values
}
