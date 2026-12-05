import { createClient } from '@supabase/supabase-js'

const mode = process.argv[2]
if (!['--invite', '--activate'].includes(mode)) {
  throw new Error('Usage: node scripts/bootstrap-system-admin.mjs --invite|--activate')
}

const url = process.env.SUPABASE_URL
const serviceRoleKey = process.env.SUPABASE_SERVICE_ROLE_KEY
const email = process.env.ADMIN_EMAIL?.trim().toLowerCase()
const fullName = process.env.ADMIN_FULL_NAME?.trim()

if (!url || !serviceRoleKey || !email || !fullName) {
  throw new Error('Set SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, ADMIN_EMAIL, and ADMIN_FULL_NAME in the secure process environment.')
}

const client = createClient(url, serviceRoleKey, {
  auth: { autoRefreshToken: false, persistSession: false }
})

const { data: existingAdmins, error: existingAdminsError } = await client
  .from('profiles')
  .select('user_id')
  .eq('role', 'SYSTEM_ADMIN')
  .limit(1)
if (existingAdminsError) throw existingAdminsError

if (mode === '--invite') {
  const redirectTo = process.env.ADMIN_INVITE_REDIRECT_URL
  if (!redirectTo) throw new Error('Set ADMIN_INVITE_REDIRECT_URL to the deployed app /set-password URL before sending the invitation.')
  if (existingAdmins.length) throw new Error('An administrator is already provisioned; bootstrap is one-time only.')
  const { data, error } = await client.auth.admin.inviteUserByEmail(email, {
    redirectTo
  })
  if (error) throw error
  if (!data.user) throw new Error('Supabase Auth did not return the invited user.')
  console.log(`Invitation sent to ${email}. Complete email verification, then rerun with --activate and ADMIN_USER_ID=${data.user.id}.`)
} else {
  const userId = process.env.ADMIN_USER_ID
  if (!userId) throw new Error('Set ADMIN_USER_ID to the invited Auth user ID before activation.')
  const { data, error } = await client.auth.admin.getUserById(userId)
  if (error) throw error
  if (!data.user || data.user.email?.toLowerCase() !== email || !data.user.email_confirmed_at) {
    throw new Error('The Auth user must match ADMIN_EMAIL and have a confirmed email before activation.')
  }
  const { data: result, error: bootstrapError } = await client.rpc('bootstrap_system_admin', {
    p_user_id: userId,
    p_email: email,
    p_full_name: fullName
  })
  if (bootstrapError) throw bootstrapError
  if (result !== userId) throw new Error('Bootstrap did not return the expected administrator identity.')
  console.log(`System administrator provisioned for verified email ${email}. Enroll TOTP MFA before accessing /admin.`)
}
