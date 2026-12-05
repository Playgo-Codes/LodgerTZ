import { createClient } from '@supabase/supabase-js'
import { z } from 'zod'
import type { Database } from '../types/database'
import type { Role } from '../types'

const config = z.object({
  url: z.string().url(),
  key: z.string().min(1)
}).safeParse({
  url: import.meta.env.VITE_SUPABASE_URL,
  key: import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY
})

export const supabase = config.success
  ? createClient<Database>(config.data.url, config.data.key)
  : null
export const isSupabaseConfigured = supabase !== null
export const demoEnabled = import.meta.env.DEV || import.meta.env.VITE_DEMO_MODE === 'true'

const profileSchema = z.object({
  role: z.enum(['RECEPTIONIST', 'LODGE_OWNER', 'COUNCIL_OFFICER', 'TRA_OFFICER']),
  lodge_id: z.string().uuid().nullable()
})

export type AuthProfile = { role: Role; lodgeId: string | null }

export async function fetchAuthProfile(userId: string): Promise<AuthProfile> {
  if (!supabase) throw new Error('Supabase is not configured.')
  const { data, error } = await supabase
    .from('profiles')
    .select('role,lodge_id')
    .eq('user_id', userId)
    .single()
  if (error) throw new Error(`Could not load the account role: ${error.message}`)
  const parsed = profileSchema.safeParse(data)
  if (!parsed.success) throw new Error('The account has no valid server-assigned portal role.')
  if (['RECEPTIONIST', 'LODGE_OWNER'].includes(parsed.data.role) && !parsed.data.lodge_id) {
    throw new Error('The account is not assigned to a lodge.')
  }
  return { role: parsed.data.role, lodgeId: parsed.data.lodge_id }
}

export function getSupabaseError(error: unknown): string {
  if (error instanceof Error) return error.message
  return 'The Supabase request failed. Please try again.'
}
