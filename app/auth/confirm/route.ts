import { redirect } from 'next/navigation'
import type { NextRequest } from 'next/server'
import { finishSignIn } from '@/lib/signIn'

/** Where the link in the sign-in email lands. Works in any browser, not only the one that asked for it. */
export async function GET(request: NextRequest) {
  const token = request.nextUrl.searchParams.get('token_hash')
  const error = token ? await finishSignIn({ token_hash: token, type: 'email' }) : 'missing token'
  redirect(error ? '/login?link=failed' : '/')
}
