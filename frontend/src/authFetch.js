import { supabase } from './supabaseClient'

// fetch() for staff/admin endpoints: attaches the logged-in user's access token,
// which the backend verifies. getSession() refreshes the token if it expired.
export async function authFetch(url, options = {}) {
  const { data: { session } } = await supabase.auth.getSession()

  return fetch(url, {
    ...options,
    headers: {
      ...options.headers,
      ...(session && { Authorization: `Bearer ${session.access_token}` }),
    },
  })
}
