import { createClient } from '@supabase/supabase-js'

const supabaseUrl = import.meta.env.VITE_SUPABASE_URL
const supabaseKey = import.meta.env.VITE_SUPABASE_KEY

export const supabase = createClient(supabaseUrl, supabaseKey, {
  // Staff use a shared device, so a login ends when the tab is closed
  // instead of being kept in localStorage.
  auth: { storage: window.sessionStorage },
})
