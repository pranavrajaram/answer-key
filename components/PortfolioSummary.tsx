import { loadPortfolio } from '@/lib/portfolio'

export default async function PortfolioSummary({ userId }: { userId: string }) {
  const { summaries } = await loadPortfolio()
  const summary = summaries.find(p => p.id === userId)
  if (!summary) return null
  const entries = [
    ['Cash available', summary.points_balance],
    ['Stock holdings', summary.stockValue],
    ['Prediction positions', summary.predictionValue],
    ['Net worth', summary.netWorth],
    ['Trading gain / loss', summary.tradingGain],
    ['Dividends received', summary.dividends],
  ] as const
  return (
    <section className="ak-card mb-5 p-4" aria-label="Your portfolio">
      <dl className="grid grid-cols-2 gap-4 sm:grid-cols-3">
        {entries.map(([label, value]) => <div key={label}>
          <dt className="text-xs text-stone-500 dark:text-stone-400">{label}</dt>
          <dd className="mt-1 font-semibold tabular-nums text-stone-900 dark:text-stone-100">{value.toLocaleString()} pts</dd>
        </div>)}
      </dl>
      <p className="mt-3 text-xs text-stone-500">Holdings use current estimated values, not guaranteed sale proceeds. Trading gain includes open positions and excludes dividends and manual point adjustments. Legacy pools use estimated payouts until settlement.</p>
    </section>
  )
}
