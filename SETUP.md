# Answer Key — Setup Guide

## 1. Create a Supabase project

Go to [supabase.com](https://supabase.com) → New project.

## 2. Run the schema

In the Supabase Dashboard → **SQL Editor**, paste and run `supabase/schema.sql`, then `supabase/addons.sql` (selling, comments and deleting markets), then `supabase/stocks.sql` and `supabase/stocks-realtime.sql` (the friend stock market).

Optionally run `supabase/seed.sql` for sample data (note: seed profiles use fake UUIDs and won't be linked to real auth users — they're just for display).

## 3. Configure environment variables

Copy `.env.local.example` to `.env.local` and fill in:

```
NEXT_PUBLIC_SUPABASE_URL=https://your-project.supabase.co
NEXT_PUBLIC_SUPABASE_ANON_KEY=your-anon-key
SUPABASE_SERVICE_ROLE_KEY=your-service-role-key
```

Find these in Supabase Dashboard → **Settings → API**.

## 4. Configure the sign-in email

One email signs players in everywhere: the website uses its link or its code, and the
iMessage app uses the code, because a link can't open an iMessage app.

In Supabase Dashboard → **Authentication**:

1. **URL Configuration**: set **Site URL** to the website's address, without a slash at the end.
2. **Email Templates**: set the body of both **Magic Link** (returning players) and
   **Confirm signup** (new players) to the contents of `supabase/sign-in-email.html`.

## 5. Run the app

```bash
npm install
npm run dev
```

Open [http://localhost:3000](http://localhost:3000).

## How it works

- **Sign in**: Enter your email, then tap the link we send you or type its code. On first login your profile is created automatically with 1000 pts.
- **Create a market**: Pick a question, define up to 6 options, set a closing time.
- **Bet**: Use the slider to pick an amount (10–500 pts). Live LMSR odds update as you move the slider — no network call needed.
- **Resolve**: Any signed-in user can resolve an unresolved market. Click an option, confirm, and payouts are distributed automatically.

## LMSR pricing

The app uses the Logarithmic Market Scoring Rule. Probabilities update continuously based on bet volume — putting more money on an option raises its price. The `b=100` liquidity constant means the market can absorb moderate bet sizes without wild swings.

## iMessage app

`ios/` holds an iMessage app for betting inside the group chat. See [ios/README.md](ios/README.md).
Existing installations need `supabase/fix-settlement.sql`, `supabase/place-bet.sql` and
`supabase/protect-points.sql`, plus `supabase/reject-events.sql` for stocks; that page lists the order.
