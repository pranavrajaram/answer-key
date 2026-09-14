# Prediction accounting and portfolio update

Implemented and tested locally on September 13, 2026. No live migrations, trades, balance corrections, or deployments were performed.

The fix branch starts from eb67b39. Before merging, reconcile the newer main commit 9e9d237, which allows any authenticated user to resolve markets. This branch's tested migration and UI restrict resolution to the creator.

## What changes

Net worth now includes cash, friend stocks at spot value, and unsettled prediction positions at estimated current value. A market that has closed to trading still has value until it settles. Once settlement pays cash, its position value becomes zero. A sold position no longer counts as a holding.

The portfolio and stats show cash available, stock holdings, prediction positions, net worth, trading gain or loss, and dividends received. Trading gain includes realized and unrealized results from the retained transaction history. It excludes dividends and manual point adjustments. Dividends retain the existing treasury-funded model.

All three pages use the same portfolio calculation. The leaderboard's position list subtracts sales. Historical graphs use recorded prediction prices and settlement timestamps, retain zeros, and avoid applying future outcomes to earlier bets.

## New prediction markets

- The buyer selects a number of whole outcome shares. The server calculates and charges the cost from current prices, rounding up to whole points.
- A sale removes the selected number of shares and credits proceeds, rounded down. The receipt uses the amount actually settled by the database.
- Each remaining winning share pays one point. Losing shares pay zero. Shares already sold do not receive a second payout.
- The database calculates price changes under a lock. The browser cannot supply replacement prices. Duplicate in-flight clicks are blocked in the UI; concurrent requests cannot overspend cash or holdings.
- Each purchase records points paid and shares acquired separately. Each trade records its resulting prices and uses the same timestamp as its cash ledger entry.
- Cancellation retains the market and its trades. It pays one divided by the number of outcomes per remaining share, rounding down once per player. For two outcomes, six remaining shares receive three points. This may differ from purchase cost. The creation page and cancellation confirmation disclose this rule.

The app remains an automated game market, with the app acting as the counterparty. New prediction payouts are not limited to that market's contributed pot. This uses virtual liquidity and is not a funded real-money exchange. The creator still controls resolution and cancellation, so trustworthy decisions remain part of the friend-group model.

## Existing markets

Reinterpreting old amounts as newly priced shares would invent transaction history and change existing contracts. The migration therefore tags existing markets as legacy pools, preserves cash and all prior trade amounts, and copies each old stake amount to its explicit share field. Prior sales still subtract from those legacy quantities.

Legacy pools stop accepting new purchases and sales after migration. Their final payouts remain pooled, based on unsold winning claims and the pot after prior sale proceeds. This fixes the former duplicate payout to sold shares. Legacy cancellation retains the old net-refund rule: points spent minus prior sale proceeds, with a minimum refund of zero.

Legacy positions count at their probability-weighted estimated payout. They cannot be sold while frozen. Because reliable old price snapshots do not exist, the combined net-worth graph starts at the migration's valuation date when legacy markets are present. Cash history remains available. Already resolved old markets retain their historical payouts; no balances are recomputed.

Previously deleted markets cannot be reconstructed from this migration. New cancellations retain history. The three unexplained historical balance differences remain untouched.

## Tests

```sh
npm run test:stocks
npm run test:stocks:db
python3 tests/database.py --fresh
npx tsc --noEmit
npm run build
```

The JavaScript suite runs 12 checks, including the actual page calculations and trade submission handlers. The PostgreSQL runner tests both stock and prediction RPCs, legacy migration preservation, signup permissions, overselling, insufficient cash, repeated settlement, cancellation, stable prices at large supplies, and concurrent purchases and sales.

The database runner creates a disposable local cluster with no network listener. It never reads .env files. The current .env.local was left unchanged; use a separate staging Supabase project for an authenticated browser smoke test. No authenticated staging browser session was tested in this task.

The original missing-position and non-finite probability checks failed before the fixes. All regression checks, TypeScript checks, changed-file lint, and the production build pass after the fixes. Repository-wide lint still has the previously noted unrelated error in supabase/functions/notify-stock-event/index.ts.

## Handoff to the deployment owner

The live site belongs to the friend's Vercel account. Use that existing deployment pipeline. Do not deploy to the similarly named project in the currently signed-in account.

1. Test with a staging copy and point the staging app at that database. Keep production credentials out of test runs.
2. Apply supabase/stock-audit-fixes.sql, then supabase/prediction-accounting.sql. A fresh database first needs schema.sql, addons.sql, and stocks.sql. The test runner verifies both installation paths.
3. Deploy this exact app revision through the friend's existing pipeline. Coordinate migration and app rollout: old pages deliberately reject prediction purchases with a refresh message, and legacy pools become frozen when the migration runs.
4. Verify signup, a new market, purchase, partial sale, resolution, and cancellation in staging. Verify the six portfolio figures and their graph endpoints against the database.
5. After production deployment, use read-only checks for balances, holdings, function permissions, and page rendering. Do not place production test trades or correct historical balances as part of this rollout.

These are forward changes to payout rules for new markets. Restoring an older app alone is not a safe rollback after new shares have been issued. Preserve database history and prepare a forward fix if needed.
