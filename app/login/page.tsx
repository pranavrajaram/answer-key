'use client'

import { use, useState } from 'react'
import { createClient } from '@/lib/supabase/client'
import ThemeSwitcher from '@/components/ThemeSwitcher'
import { signIn } from './actions'

export default function LoginPage({ searchParams }: { searchParams: Promise<{ link?: string }> }) {
  const linkFailed = use(searchParams).link === 'failed'
  const [email, setEmail] = useState('')
  const [code, setCode] = useState('')
  const [sent, setSent] = useState(false)
  const [loading, setLoading] = useState(false)
  const [error, setError] = useState<string | null>(
    linkFailed ? 'That link has expired or was already used. Ask for a new one.' : null
  )
  const supabase = createClient()

  async function handleSubmit(e: React.FormEvent) {
    e.preventDefault()
    setLoading(true)
    setError(null)

    if (sent) {
      // Redirects on success, so a result always means it failed.
      const result = await signIn(email, code.trim())
      setError(result?.error ?? null)
    } else {
      const { error } = await supabase.auth.signInWithOtp({ email })
      if (error) setError(error.message)
      else setSent(true)
    }
    setLoading(false)
  }

  return (
    <div className="ak-page relative flex flex-col items-center justify-center px-4">
      <div className="absolute right-4 top-4 sm:right-6 sm:top-6">
        <ThemeSwitcher compact />
      </div>
      <div className="w-full max-w-sm">
        <div className="mb-8 text-center">
          <h1 className="text-3xl font-semibold tracking-tight text-stone-950 dark:text-stone-100">Answer Key</h1>
          <p className="mt-2 text-sm text-stone-500 dark:text-stone-400">A quiet prediction market for friends.</p>
        </div>

        <form onSubmit={handleSubmit} className="ak-card space-y-4 p-6">
          {sent ? (
            <div>
              <label htmlFor="code" className="mb-1 block text-sm font-semibold text-stone-700 dark:text-stone-300">
                Check your email
              </label>
              <p className="mb-3 text-sm text-stone-500 dark:text-stone-400">
                Tap the link we sent to <strong>{email}</strong>, or type the code from it here. If you don&apos;t see it, check your spam folder.
              </p>
              <input
                key="code"
                id="code"
                type="text"
                inputMode="numeric"
                autoComplete="one-time-code"
                value={code}
                onChange={e => setCode(e.target.value)}
                required
                autoFocus
                className="ak-field tabular-nums"
              />
            </div>
          ) : (
            <div>
              <label htmlFor="email" className="mb-1 block text-sm font-semibold text-stone-700 dark:text-stone-300">
                Email address
              </label>
              <input
                key="email"
                id="email"
                type="email"
                autoComplete="email"
                value={email}
                onChange={e => setEmail(e.target.value)}
                placeholder="you@example.com"
                required
                className="ak-field"
              />
            </div>
          )}

          {error && (
            <p className="text-sm text-red-600 dark:text-red-400">{error}</p>
          )}

          <button type="submit" disabled={loading} className="ak-button-primary w-full">
            {loading ? (sent ? 'Signing in…' : 'Sending…') : sent ? 'Sign in' : 'Email me a sign-in link'}
          </button>

          <button
            type="button"
            disabled={loading || !email}
            onClick={() => { setSent(!sent); setCode(''); setError(null) }}
            className="ak-link w-full text-center text-sm font-semibold"
          >
            {sent ? 'Use a different email' : 'I already have a code'}
          </button>
        </form>
      </div>
    </div>
  )
}
