/* eslint-disable @typescript-eslint/no-require-imports -- Node test loader compiles the actual TS pages. */
const assert = require('node:assert/strict')
const { test } = require('node:test')
const fs = require('node:fs')
const path = require('node:path')
const Module = require('node:module')
const ts = require('typescript')

// Load the actual page functions with an in-memory Supabase response.
for (const ext of ['.ts', '.tsx']) require.extensions[ext] = (mod, filename) => {
  mod._compile(ts.transpileModule(fs.readFileSync(filename, 'utf8'), {
    compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.CommonJS, jsx: ts.JsxEmit.ReactJSX, esModuleInterop: true },
  }).outputText, filename)
}
let tables
let hookReact, client, router
function query(table) {
  let rows = [...(tables[table] ?? [])], single = false, start = 0, end = Infinity
  const q = {
    select() { return q },
    eq(key, value) { rows = rows.filter(r => r[key] === value); return q },
    not(key, op, value) { rows = rows.filter(r => r[key] !== value); return q },
    gt(key, value) { rows = rows.filter(r => r[key] > value); return q },
    in(key, values) { rows = rows.filter(r => values.includes(r[key])); return q },
    order(key, { ascending = true } = {}) { rows.sort((a, b) => (a[key] < b[key] ? -1 : a[key] > b[key] ? 1 : 0) * (ascending ? 1 : -1)); return q },
    range(a, b) { start = a; end = b; return q },
    single() { single = true; return q },
    then(resolve) { return Promise.resolve({ data: single ? rows[0] : rows.slice(start, end === Infinity ? undefined : end + 1), error: null }).then(resolve) },
  }
  return q
}
const originalLoad = Module._load
Module._load = function (name, parent, ...args) {
  if (name === 'react' && hookReact) return hookReact
  if (name === '@/lib/supabase/client' && client) return { createClient: () => client }
  if (name === 'next/navigation' && router) return { useRouter: () => router }
  if (name === '@/lib/supabase/server') return { createClient: async () => ({ from: query, rpc: () => query('transactions'), auth: { getUser: async () => ({ data: { user: { id: 'a' } } }) } }) }
  if (name.startsWith('@/')) name = path.resolve(__dirname, '..', name.slice(2))
  return originalLoad.call(this, name, parent, ...args)
}
function find(node, name) {
  if (!node || typeof node !== 'object') return null
  if (node.type?.name === name) return node
  for (const child of [node.props?.children].flat(Infinity)) {
    const match = find(child, name)
    if (match) return match
  }
  return null
}
const t = day => `2026-09-${String(day).padStart(2, '0')}T00:00:00.000Z`
function seed() {
  tables = {
    profiles: [{ id: 'a', username: 'Alice', points_balance: 875, created_at: t(1) }],
    stocks: [{ id: 's', ticker: 'ALIC', base_price: 20, slope: 0.5, shares_outstanding: 10, created_at: t(1) }],
    stock_holdings: [{ stock_id: 's', user_id: 'a', shares: 10 }],
    stock_trades: [{ id: 'trade', stock_id: 's', user_id: 'a', side: 'buy', shares: 10, spot_after: 15, created_at: t(2) }],
    stock_events: [{ id: 'event', stock_id: 's', multiplier: 2, status: 'applied', applied_at: t(3), created_at: t(3) }],
    transactions: [{ id: 'txn', user_id: 'a', amount: -125, reason: 'Bought stock', created_at: t(2) }],
    bets: [], markets: [],
  }
}
test('holding a stock through a price event updates the net-worth graph without another trade', async () => {
  seed()
  const page = await require('../app/stats/page.tsx').default()
  const metrics = find(page, 'StatsGraph').props.metrics
  const points = metrics.find(m => m.option.key === 'netWorth').series[0].points
  assert.equal(points.at(-1).value, 1125)
  assert.equal(points.find(p => p.timestamp === t(3))?.value, 1125)
  const zero = metrics.find(m => m.option.key === 'totalBets').series[0].points.at(-1)
  assert.equal(zero.value, 0, 'Zero is a real data point')
})
test('stock trend records an event at its application time', async () => {
  seed()
  const page = await require('../app/stocks/page.tsx').default()
  const points = find(page, 'StockTrendChart').props.series[0].points
  assert.equal(points.find(p => p.t === Date.parse(t(3)))?.price, 25)
})

test('sale and zero holdings reconcile the graph to current net worth', async () => {
  seed()
  tables.stock_trades.push({ id: 'sale', stock_id: 's', user_id: 'a', side: 'sell', shares: 10, spot_after: 20, created_at: t(4) })
  tables.stock_holdings[0].shares = 0
  tables.stocks[0].shares_outstanding = 0
  tables.profiles[0].points_balance += 223
  tables.transactions.push({ id: 'sale-txn', user_id: 'a', amount: 223, created_at: t(4) })
  const page = await require('../app/stats/page.tsx').default()
  const metric = find(page, 'StatsGraph').props.metrics.find(m => m.option.key === 'netWorth')
  assert.equal(metric.series[0].points.at(-1).value, 1098)
})

test('paged reads retain all rows even when the server caps each response', async () => {
  const { allRows } = require('../lib/supabase/allRows.ts')
  const rows = Array.from({ length: 1203 }, (_, id) => ({ id }))
  const result = await allRows({ range: async (a, b) => ({ data: rows.slice(a, Math.min(b + 1, a + 200)), error: null }) })
  assert.equal(result.data.length, 1203)
  await assert.rejects(() => allRows({ range: async () => ({ data: null, error: { message: 'Read failed' } }) }), /Read failed/)
})

test('trade panel uses the settled receipt, refreshes immediately and blocks duplicate/fractional trades', async () => {
  let state = [], cursor = 0, resolveTrade, calls = 0, refreshes = 0, lastCall
  hookReact = {
    useState(initial) { const i = cursor++; if (!(i in state)) state[i] = initial; return [state[i], v => { state[i] = v }] },
    useRef(initial) { const i = cursor++; return state[i] ??= { current: initial } },
    useTransition: () => [false, fn => fn()],
  }
  client = { rpc: (name, args) => { lastCall = { name, args }; calls++; return new Promise(resolve => { resolveTrade = resolve }) } }
  router = { refresh: () => { refreshes++ } }
  const Panel = require('../components/TradePanel.tsx').default
  const props = { stock: { id: 's', tradable: true, base_price: 10, slope: 0.5, shares_outstanding: 10 }, profile: { points_balance: 1000 }, yourShares: 5 }
  const render = () => { cursor = 0; return Panel(props) }
  function nodes(node, predicate) {
    if (!node || typeof node !== 'object') return []
    return [...(predicate(node) ? [node] : []), ...[node.props?.children].flat(Infinity).flatMap(c => nodes(c, predicate))]
  }
  let tree = render()
  nodes(tree, n => n.type === 'button' && n.props.children === 'sell')[0].props.onClick()
  tree = render()
  let button = nodes(tree, n => n.type === 'button').at(-1)
  const pending = button.props.onClick()
  await button.props.onClick()
  assert.equal(calls, 1)
  resolveTrade({ data: 77, error: null })
  await pending
  tree = render()
  assert.ok(nodes(tree, n => typeof n.props.children === 'string' && n.props.children === 'Sold 1 share for 77 pts').length)
  assert.equal(refreshes, 1)
  nodes(tree, n => n.type === 'input' && n.props.type === 'number')[0].props.onChange({ target: { value: '1.5' } })
  button = nodes(render(), n => n.type === 'button').at(-1)
  assert.equal(button.props.disabled, true)
  await button.props.onClick()
  assert.equal(calls, 1)
  state = []
  const market = { id: 'm', accounting_version: 2, options: ['Yes','No'], q_values: [50,50], b: 100, closes_at: '2099-01-01' }
  const Buy = require('../components/BetPanel.tsx').default
  const renderBuy = () => { cursor = 0; return Buy({ market, profile: { points_balance: 1000 } }) }
  nodes(renderBuy(), n => n.type === 'button')[0].props.onClick()
  nodes(renderBuy(), n => n.type === 'input')[0].props.onChange({ target: { value: '10' } })
  const buying = nodes(renderBuy(), n => n.type === 'button').at(-1).props.onClick()
  assert.deepEqual(lastCall, { name: 'buy_prediction', args: { p_market_id: 'm', p_option: 'Yes', p_shares: 10 } })
  resolveTrade({ data: 6, error: null }); await buying
  assert.ok(nodes(renderBuy(), n => n.props.children === 'Bought 10 shares for 6 pts').length)
  state = []
  const Sell = require('../components/SellPanel.tsx').default
  const renderSell = () => { cursor = 0; return Sell({ market, positions: [{ option: 'Yes', net: 3 }] }) }
  const selling = nodes(renderSell(), n => n.type === 'button').at(-1).props.onClick()
  assert.equal(lastCall.args.p_shares, 3, 'Submit the clamped quantity shown to the user')
  resolveTrade({ data: 1, error: null }); await selling
  assert.equal(refreshes, 3)
  hookReact = client = router = undefined
})

test('splitting a sale cannot create points from a buy/sell round trip', () => {
  const { buyTotal, sellTotal } = require('../lib/stockMarket.ts')
  const paid = buyTotal(10.3, 0.5, 0, 3).total
  const received = [3, 2, 1].reduce((sum, supply) => sum + sellTotal(10.3, 0.5, supply, 1).net, 0)
  assert.ok(received <= paid, `Paid ${paid}, received ${received} without any price event or other trader`)
})

test('stock charts plot elapsed time with steps instead of invented slopes', () => {
  const React = require('react')
  const { renderToStaticMarkup } = require('react-dom/server')
  const Chart = require('../components/StockChart.tsx').default
  const html = renderToStaticMarkup(React.createElement(Chart, {
    points: [{ t: 0, price: 10 }, { t: 1, price: 20 }, { t: 10, price: 10 }],
  }))
  assert.match(html, /H66\.4 V8\.0 H592\.0 V152\.0/)
  const { buyTotal, sellTotal } = require('../lib/stockMarket.ts')
  for (const base of [0.1, 0.3, 10.3, 100.3]) for (let shares = 1; shares <= 20; shares++) {
    const paid = buyTotal(base, 0.5, 0, shares).total
    let received = 0
    for (let supply = shares; supply > 0; supply--) received += sellTotal(base, 0.5, supply, 1).net
    assert.ok(received <= paid)
  }
})

test('net worth includes unsold prediction shares at their current price', async () => {
  seed()
  tables.markets = [{ id: 'm', question: 'Test', options: ['Yes','No'], q_values: [50,50], b: 100, accounting_version: 2, created_at: t(1), valuation_started_at: t(1), closes_at: '2099-01-01', resolved_option: null, resolved_at: null, cancelled_at: null }]
  tables.bets = [{ id: 'b', user_id: 'a', market_id: 'm', option: 'Yes', amount: 35, shares: 60, q_after: [50,50], created_at: t(4) }]
  tables.profiles[0].points_balance -= 35
  tables.transactions.push({ id: 'p', user_id: 'a', amount: -35, kind: 'prediction', market_id: 'm', created_at: t(4) })
  const page = await require('../app/stats/page.tsx').default()
  const metric = find(page, 'StatsGraph').props.metrics.find(m => m.option.key === 'netWorth')
  assert.equal(metric.series[0].points.at(-1).value, 1120)
})

test('prediction probabilities stay finite for large share supplies', () => {
  const { lmsrProb } = require('../lib/lmsr.ts')
  assert.equal(lmsrProb([100000,100000], 0, 100), 0.5)
})

test('dividends and manual adjustments do not masquerade as trading gains', async () => {
  seed()
  tables.transactions[0].kind = 'stock'
  tables.transactions.push({ id: 'dividend', user_id: 'a', amount: 8, kind: 'dividend', created_at: t(4) })
  tables.transactions.push({ id: 'adjustment', user_id: 'a', amount: 500, kind: 'other', created_at: t(4) })
  tables.profiles[0].points_balance += 508
  const { summaries } = await require('../lib/portfolio.ts').loadPortfolio()
  assert.equal(summaries[0].dividends, 8)
  assert.equal(summaries[0].tradingGain, 125)
  assert.equal(summaries[0].netWorth, 1633)
})

test('closed predictions retain value until settlement, then become cash once', async () => {
  seed()
  tables.stock_holdings = []; tables.stock_trades = []; tables.stock_events = []; tables.transactions = []
  tables.profiles[0].points_balance = 994
  tables.markets = [{ id: 'm', options: ['Yes', 'No'], q_values: [60,50], b: 100, accounting_version: 2, created_at: t(1), valuation_started_at: t(1), closes_at: t(3), resolved_option: 'Yes', resolved_at: t(5), cancelled_at: null }]
  tables.bets = [{ id: 'b', user_id: 'a', market_id: 'm', option: 'Yes', amount: 6, shares: 10, q_after: [60,50], created_at: t(2) }]
  tables.transactions = [{ id: 'buy', user_id: 'a', amount: -6, kind: 'prediction', market_id: 'm', created_at: t(2) }, { id: 'paid', user_id: 'a', amount: 10, kind: 'payout', market_id: 'm', created_at: t(5) }]
  tables.profiles[0].points_balance += 10
  const { predictionValues } = require('../lib/predictionPositions.ts')
  assert.ok(predictionValues(tables.markets, tables.bets, [], Date.parse(t(4))).a > 5)
  assert.equal(predictionValues(tables.markets, tables.bets, [], Date.parse(t(5))).a, undefined)
  const page = await require('../app/stats/page.tsx').default()
  const metrics = find(page, 'StatsGraph').props.metrics
  assert.equal(metrics.find(m => m.option.key === 'netWorth').series[0].points.at(-1).value, 1004)
  assert.equal(metrics.find(m => m.option.key === 'marketsWon').series[0].points.find(p => p.timestamp === t(2)).value, 0)
})

test('cancellation and partial sales retain history without adding closed positions', () => {
  const { predictionValues, predictionPayouts } = require('../lib/predictionPositions.ts')
  const market = { id: 'm', options: ['Yes','No'], q_values: [56,50], b: 100, accounting_version: 2, created_at: t(1), valuation_started_at: t(1), cancelled_at: t(5) }
  const bets = [{ market_id: 'm', user_id: 'a', option: 'Yes', amount: 6, shares: 10, q_after: [60,50], created_at: t(2) }]
  const sells = [{ market_id: 'm', user_id: 'a', option: 'Yes', shares: 4, proceeds: 2, q_after: [56,50], created_at: t(3) }]
  assert.deepEqual(predictionPayouts(market, bets, sells, 'Yes'), [{ userId: 'a', payout: 6 }])
  assert.ok(predictionValues([market], bets, sells, Date.parse(t(4))).a > 3)
  assert.deepEqual(predictionValues([market], bets, sells), {})
  assert.ok(predictionValues([market], bets, sells, Date.parse(t(2))).a > 5, 'Historical value uses the recorded price and holdings at that time')
})
