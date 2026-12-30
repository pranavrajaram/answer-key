import { cookies } from 'next/headers'
import type { VerifyOtpParams } from '@supabase/supabase-js'
import { createClient } from './supabase/server'

/**
 * Finishes signing in with the code or the link from the email, and creates the
 * profile on a first visit. Returns what went wrong, or null.
 */
export async function finishSignIn(proof: VerifyOtpParams): Promise<string | null> {
  const supabase = await createClient()
  const { data: { user }, error } = await supabase.auth.verifyOtp(proof)
  if (error) return error.message
  if (!user) return 'Could not sign in. Ask for a new email.'

  // Leaves an existing player's name and points alone.
  const { error: profileError } = await supabase.from('profiles').upsert(
    {
      id: user.id,
      username: user.email?.split('@')[0] ?? `user_${user.id.slice(0, 6)}`,
      points_balance: 1000,
    },
    { onConflict: 'id', ignoreDuplicates: true },
  )
  if (!profileError) return null

  // Staying signed in without a profile would lock the player out of the login page.
  const cookieStore = await cookies()
  for (const { name } of cookieStore.getAll()) {
    if (name.startsWith('sb-')) cookieStore.delete(name)
  }
  return `${profileError.message}. Ask for a new email and try again.`
}
