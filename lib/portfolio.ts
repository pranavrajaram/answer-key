import { cache } from 'react'
import { createClient } from '@/lib/supabase/server'
import { allRows } from './supabase/allRows'
import { spotPrice } from './stockMarket'
import { predictionValues } from './predictionPositions'
import type { Bet, Market, PortfolioTransaction, PredictionSale, Profile, Stock, StockHolding } from './types'

// One request-scoped read shared by the portfolio, leaderboard and statistics.
export const loadPortfolio = cache(async () => {
  const db = await createClient()
  const [{ data: profiles }, { data: stocks }, { data: holdings }, { data: markets }, { data: bets }, { data: sells }, { data: ledger }] = await Promise.all([
    allRows<Profile>(db.from('profiles').select('*').order('id')),
    allRows<Stock>(db.from('stocks').select('*').order('id')),
    allRows<StockHolding>(db.from('stock_holdings').select('*').order('stock_id').order('user_id')),
    allRows<Market>(db.from('markets').select('*').order('id')),
    allRows<Bet>(db.from('bets').select('*').order('created_at').order('id')),
    allRows<PredictionSale>(db.from('sells').select('*').order('created_at').order('id')),
    allRows<PortfolioTransaction>(db.rpc('get_portfolio_ledger').order('created_at').order('id')),
  ])
  const predictionByUser = predictionValues(markets, bets, sells)
  const prices = new Map(stocks.map(s => [s.id, spotPrice(s.base_price, s.slope, s.shares_outstanding)]))
  const summaries = profiles.map(profile => {
    const stockValue = Math.round(holdings.filter(h => h.user_id === profile.id).reduce((sum, h) => sum + h.shares * (prices.get(h.stock_id) ?? 0), 0))
    const predictionValue = Math.round(predictionByUser[profile.id] ?? 0)
    const movements = ledger.filter(t => t.user_id === profile.id)
    const dividends = movements.filter(t => t.kind === 'dividend').reduce((sum, t) => sum + t.amount, 0)
    const tradingCash = movements.filter(t => ['stock', 'prediction', 'payout', 'refund'].includes(t.kind)).reduce((sum, t) => sum + t.amount, 0)
    return { ...profile, stockValue, predictionValue, dividends,
      tradingGain: stockValue + predictionValue + tradingCash,
      netWorth: profile.points_balance + stockValue + predictionValue }
  })
  return { profiles, stocks, holdings, markets, bets, sells, ledger, summaries }
})
