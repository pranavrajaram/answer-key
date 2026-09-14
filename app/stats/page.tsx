import { redirect } from 'next/navigation'
import { createClient } from '@/lib/supabase/server'
import { allRows } from '@/lib/supabase/allRows'
import { loadPortfolio } from '@/lib/portfolio'
import { stockHistory } from '@/lib/stockMarket'
import { predictionValues } from '@/lib/predictionPositions'
import type { StockEvent, StockTrade } from '@/lib/types'
import Navbar from '@/components/Navbar'
import PortfolioSummary from '@/components/PortfolioSummary'
import TabNav from '@/components/TabNav'
import StatsGraph, { type StatsMetricData, type StatsMetricKey, type StatsMetricOption } from '@/components/StatsGraph'

export const revalidate = 0

export default async function StatsPage() {
  const supabase = await createClient()
  const { data: { user } } = await supabase.auth.getUser()
  if (!user) redirect('/login')
  const [portfolio, { data: trades }, { data: events }] = await Promise.all([
    loadPortfolio(),
    allRows<StockTrade>(supabase.from('stock_trades').select('*').order('created_at').order('id')),
    allRows<StockEvent>(supabase.from('stock_events').select('*').eq('status', 'applied').order('id')),
  ])
  const { profiles, stocks, markets, bets, sells, ledger, summaries } = portfolio
  const now = new Date().toISOString()
  const nowMs = Date.parse(now)
  const histories = new Map(stocks.map(s => [s.id, stockHistory(s, trades.filter(t => t.stock_id === s.id), events.filter(e => e.stock_id === s.id), nowMs)]))
  const times = new Set([now, ...profiles.flatMap(p => p.created_at ? [p.created_at] : []),
    ...ledger.map(t => t.created_at), ...trades.map(t => t.created_at),
    ...bets.map(b => b.created_at), ...sells.map(s => s.created_at),
    ...events.flatMap(e => e.applied_at ? [e.applied_at] : []),
    ...markets.flatMap(m => [m.valuation_started_at, m.resolved_at, m.cancelled_at].filter((t): t is string => !!t)),
  ])
  const timestamps = [...times].sort((a, b) => Date.parse(a) - Date.parse(b))
  // ponytail: replay history in memory for this friend group; aggregate in SQL if history grows large.
  const predictionHistory = timestamps.map(t => predictionValues(markets, bets, sells, Date.parse(t)))
  const legacyStart = Math.max(0, ...markets.filter(m => m.accounting_version === 1).map(m => Date.parse(m.valuation_started_at)))
  const options: StatsMetricOption[] = [
    { key: 'netWorth', label: 'Net worth', description: 'Cash plus stock holdings and unsettled prediction positions. History begins when reliable position valuation is available.', valueFormat: 'number' },
    { key: 'balance', label: 'Cash balance', description: 'Spendable points. Buying moves cash into holdings; selling moves it back.', valueFormat: 'number' },
    { key: 'totalWagered', label: 'Prediction purchases', description: 'Cumulative points paid for prediction positions.', valueFormat: 'number' },
    { key: 'totalBets', label: 'Prediction purchases count', description: 'Number of prediction purchases.', valueFormat: 'number' },
    { key: 'marketsWon', label: 'Markets won', description: 'Resolved markets with a recorded winning payout.', valueFormat: 'number' },
    { key: 'winRate', label: 'Win rate', description: 'Share of entered resolved markets with a winning payout. Profitable sales are included in trading gain instead.', valueFormat: 'percent' },
  ]
  const palette = ['#0f766e', '#14b8a6', '#0891b2', '#7c3aed', '#f97316', '#dc2626', '#4f46e5']
  const metrics: StatsMetricData[] = options.map(option => ({ option, series: summaries.map((p, index) => {
    const userLedger = ledger.filter(t => t.user_id === p.id)
    const opening = p.points_balance - userLedger.reduce((sum, t) => sum + t.amount, 0)
    return { userId: p.id, username: p.username, color: palette[index % palette.length], points: timestamps.map((timestamp, ti) => {
      const ts = Date.parse(timestamp)
      const txns = userLedger.filter(t => Date.parse(t.created_at) <= ts)
      const buys = bets.filter(b => b.user_id === p.id && Date.parse(b.created_at) <= ts)
      const resolved = markets.filter(m => m.resolved_option && Date.parse(m.resolved_at ?? now) <= ts && buys.some(b => b.market_id === m.id))
      const wins = new Set(txns.filter(t => t.kind === 'payout' && t.market_id).map(t => t.market_id))
      const balance = opening + txns.reduce((sum, t) => sum + t.amount, 0)
      const held = new Map<string, number>()
      for (const trade of trades.filter(t => t.user_id === p.id && Date.parse(t.created_at) <= ts)) {
        held.set(trade.stock_id, (held.get(trade.stock_id) ?? 0) + (trade.side === 'buy' ? trade.shares : -trade.shares))
      }
      let stockValue = 0
      for (const [stockId, shares] of held) {
        let price = 0
        for (const point of histories.get(stockId) ?? []) if (point.t <= ts) price = point.price
        stockValue += shares * price
      }
      const values: Record<StatsMetricKey, number | null> = {
        balance, netWorth: ts < legacyStart ? null : balance + Math.round(stockValue) + Math.round(predictionHistory[ti][p.id] ?? 0),
        totalWagered: buys.reduce((sum, b) => sum + b.amount, 0), totalBets: buys.length,
        marketsWon: wins.size, winRate: resolved.length ? resolved.filter(m => wins.has(m.id)).length / resolved.length : null,
      }
      const value = p.created_at && Date.parse(p.created_at) > ts ? null : values[option.key]
      return { timestamp, value, annotation: value === null ? 'null' as const : null }
    }) }
  }) }))
  const rows = [...summaries].sort((a, b) => b.netWorth - a.netWorth).map(p => {
    const purchases = bets.filter(b => b.user_id === p.id)
    const paid = ledger.filter(t => t.user_id === p.id && t.kind === 'payout')
    const entered = markets.filter(m => m.resolved_option && purchases.some(b => b.market_id === m.id))
    const won = entered.filter(m => paid.some(t => t.market_id === m.id))
    return { ...p, wagered: purchases.reduce((sum, b) => sum + b.amount, 0),
      winRate: entered.length ? `${Math.round(won.length / entered.length * 100)}%` : '—',
      marketsWon: `${won.length}/${entered.length}`, bestWin: Math.max(0, ...paid.map(t => t.amount)) }
  })
  return <div className="ak-page">
    <Navbar profile={profiles.find(p => p.id === user.id) ?? null} />
    <main className="ak-container py-6 sm:py-8">
      <h1 className="mb-4 text-2xl font-semibold text-stone-950 dark:text-stone-100">Stats</h1>
      <TabNav />
      <PortfolioSummary userId={user.id} />
      <StatsGraph metrics={metrics} defaultMetric="netWorth" />
      <div className="ak-card mt-5 overflow-x-auto">
        <table className="w-full text-sm">
          <thead><tr>{['Player', 'Cash', 'Stocks', 'Predictions', 'Net worth', 'Trading gain / loss', 'Dividends', 'Wagered', 'Win rate', 'Markets won', 'Best win'].map(label => <th key={label} className="whitespace-nowrap px-4 py-3 text-left text-stone-500">{label}</th>)}</tr></thead>
          <tbody>{rows.map(p => <tr key={p.id} className="border-t border-stone-200 dark:border-stone-700">
            <td className="px-4 py-3 font-medium">{p.username}{p.id === user.id ? ' · you' : ''}</td>
            {[p.points_balance, p.stockValue, p.predictionValue, p.netWorth, p.tradingGain, p.dividends, p.wagered, p.winRate, p.marketsWon, p.bestWin].map((value, i) => <td key={i} className="px-4 py-3 tabular-nums">{value.toLocaleString()}</td>)}
          </tr>)}</tbody>
        </table>
      </div>
    </main>
  </div>
}
