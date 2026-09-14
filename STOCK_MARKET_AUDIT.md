# Stock market audit

Audited September 12, 2026. Fixes are local and tested. Nothing has been deployed or migrated in production.

September 13 follow-up: prediction accounting and open-position valuation are now implemented locally. See [Prediction accounting and deployment handoff](PREDICTION_ACCOUNTING.md) for the current behavior, transition rules, and tests. The findings below describe the initial audit.

## What was wrong

| Finding | Evidence | Fix |
| --- | --- | --- |
| Holdings gains missing from history | A held position worth 250 points after an event remained valued at 150 in the stats graph until another trade. | Reconstruct prices from both trades and applied events. All stock graphs, share images, 24-hour changes, and net-worth history use that history. |
| Stale points and holdings | TradePanel waited 1.2 seconds before refreshing and enabled another trade during that delay. Stats and the leaderboard had no stock subscription. | Refresh immediately after settlement, block duplicate in-flight submissions, subscribe through the navbar, and refresh visible tabs every 30 seconds or on focus. |
| Incorrect sale receipts | Success messages used the old browser quote, not the integer returned by sell_stock. | Show the actual settled amount returned by the RPC. |
| Rounding could create points | Buy three shares at base 10.3 for 33 points, then sell individually for 34 with no outside price movement. SQL also rounded some half points differently from JavaScript. | Round buy principal up and sale principal down. Keep the same rule in the browser and SQL. This changes future receipts by at most one point per trade compared with nearest rounding, before fees. Historical balances are preserved. |
| Other players' balance graphs lacked cash movements | The stats page queried transactions, but RLS only permits reading your own rows. Other players' cash lines therefore used their current balance throughout history. | Add authenticated get_stats_transactions RPC with amounts, timestamps, and a market-win flag. Private reason text stays private. |
| Misleading chart geometry | Detail charts spaced trades equally regardless of time. Stats smoothed between samples and hid zero values. | Use actual elapsed time, step paths at recorded changes, and keep zero values. Stats opens on net worth. |
| Truncated histories | Unpaginated Supabase reads could omit older activity once response limits were reached. | Page collection queries in stable order and fail on query errors rather than showing missing data as zero. |
| Permissions allowed bypassing the game | Anonymous callers could execute _apply_stock_event. Players could edit their own points/admin flag or insert ledger rows. | Restrict internal RPCs, protect wallet/admin fields, and keep ledger writes inside server functions. Restrict direct prediction-market mutations that share the wallet. |
| An admin dispute applied the event | confirm_event treated any admin vote as approval. | Admin approval requires a positive vote. |
| Ambiguous values | Position value at spot looked like the proceeds from selling everything. Events displayed a percentage as if it changed the whole spot price. | Show a separate sell-all estimate after fees and price impact. Label event changes as base-price changes and explain treasury-limited dividends. |

## What checked out in production

Only read queries were used. At the time of inspection:

- Six stocks, 13 holding rows, 23 trades, and 12 applied events.
- Every holding matched its net bought-minus-sold shares.
- Every stock's outstanding supply matched its holdings.
- All stock trade cash totals matched their corresponding transaction entries for all six players.
- The seven deployed stock pricing/trading/event function bodies matched the original repository SQL.
- There were 276 point transactions. Three accounts reconciled to a 1,000-point opening balance. Three others implied opening balances of 1,080, 1,400, and 1,500.

Those last differences are not evidence of missing stock-sale credits. They could reflect opening balances, manual adjustments, or missing older ledger entries. Do not rewrite anyone's balance without establishing the cause. Confirmation from the owner is pending.

## How the points should work

Spendable cash decreases when buying and increases when selling or receiving a dividend. A stock price increase raises the value of an existing holding, not spendable cash. Net worth is cash plus shares valued at the current spot price.

Selling lowers the price along the curve, so selling all shares returns less than shares multiplied by the starting spot price. Fees and whole-point rounding also affect proceeds. The position panel now shows both figures.

Events multiply the base price, not the entire spot price. For example, a base of 10 plus a share component of 5 is a spot price of 15. A 15% base increase makes the spot price 16.5, a 10% total increase.

## Validation

Run from the repository root:

```sh
npm run test:stocks
npm run test:stocks:db
python3 tests/database.py --fresh
npx tsc --noEmit
npm run build
```

The database runner creates and removes an isolated PostgreSQL cluster with no network listener. It does not read .env files or connect to Supabase. PostgreSQL binaries must be on PATH.

The tests cover held-stock event gains, sale history, zero values, pagination, query errors, actual trade receipts, immediate refreshes, duplicate submissions, fractional-share rejection, rounding arbitrage, partial/full sales, insufficient cash, overselling, dividends, repeated confirmations, admin disputes, signup compatibility, permissions, and concurrent buys/sells.

Tests exercise actual SQL RPCs and actual page/component logic with local data. They do not replace a full authenticated browser smoke test against an isolated Supabase staging project. No production test accounts or trades were created.

The original regression cases failed before the fixes. The updated tests pass against both an existing schema plus migration and a fresh schema. The production build and TypeScript checks pass. Lint passes for changed files. Repository-wide lint has an existing no-explicit-any error in supabase/functions/notify-stock-event/index.ts:50.

## Deployment

The migration is supabase/stock-audit-fixes.sql. It replaces functions and tightens grants in one transaction. It does not rewrite existing holdings, balances, or trades. It preserves the old signup request format, so it can run before the app deployment. Coordinate the rounding-rule rollout with the app update so old tabs do not retain older quotes.

Deployment is blocked on the hosting target. The live domain recorded in this repo is traphouseanswerkey.vercel.app. The signed-in Vercel account cannot inspect that deployment. Its similarly named traphouse-answerkey project is not a verified target. Do not deploy there or apply half of the rollout while this is unresolved.

Once the correct target is available, validate an authenticated staging session, apply the migration, deploy the app to that verified project, then use read-only production checks to verify function permissions, graph endpoints, and ledger consistency. Do not repair the three unexplained balances as part of deployment.

## Improvements worth doing next

1. Add price limits and an idempotency key to trades. The new receipt is accurate, but another player's trade can still move the quote before submission. A lost network response can also leave a user unsure whether retrying would place a second trade.
2. Set explicit rules for custom events. Two cooperating users can approve repeated large multipliers and manufacture gains. Fees do not fund price-event gains. The current economy is not closed under those events, despite the original plan's claim.
3. Record future admin point adjustments in the ledger. Add a read-only reconciliation report so unexplained balance differences have a clear starting date and owner.
4. Completed locally in the September 13 follow-up. The initial prediction-market finding was: It shares the wallet, accepts client-provided q_values, and treats bet amounts as share counts when selling. Its resolution/win-rate history also uses the final result at the bet date rather than the resolution date. Permissions fixes do not settle those accounting questions.
5. Open prediction positions now count in net worth in the local follow-up. Also decide whether rankings should use spot value or sell-all value, since a player's own buying raises spot value.
6. Persist an explicit event price snapshot if admins need to edit stock bases/slopes or delete history. The current reconstruction assumes complete retained trade/event records and an unchanged slope. For larger groups, move historical aggregation into SQL; the current application scans are appropriate for six players but grow with history.
