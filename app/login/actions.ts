'use server'

import { redirect } from 'next/navigation'
import { finishSignIn } from '@/lib/signIn'

export async function signIn(email: string, code: string): Promise<{ error: string }> {
  const error = await finishSignIn({ email, token: code, type: 'email' })
  if (error) return { error }
  redirect('/')
}
