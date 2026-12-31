import { useEffect, useState } from 'react'
import { supabase } from '../supabaseClient'

// This only decides what to show. Real protection is on the server: the backend
// and the database policies check the same role on every request.
const ALLOWED_ROLES = {
  staff: ['staff', 'admin'],
  admin: ['admin'],
}

export default function ProtectedRoute({ role, children }) {
  const [session, setSession] = useState(undefined)  // undefined = still checking
  const [email, setEmail] = useState('')
  const [password, setPassword] = useState('')
  const [error, setError] = useState(null)
  const [loading, setLoading] = useState(false)

  useEffect(() => {
    // Fires once with the stored session, then on every sign in or out
    const { data: { subscription } } = supabase.auth.onAuthStateChange(
      (_event, newSession) => setSession(newSession)
    )
    return () => subscription.unsubscribe()
  }, [])

  async function handleSubmit(e) {
    e.preventDefault()
    setLoading(true)
    setError(null)

    const { error: signInError } = await supabase.auth.signInWithPassword({ email, password })
    if (signInError) {
      setError(signInError.message)
    }
    setPassword('')
    setLoading(false)
  }

  if (session === undefined) return <p>Loading...</p>

  const heading = role === 'staff' ? 'Staff access' : 'Admin access'

  if (!session) {
    return (
      <div>
        <h1>{heading}</h1>
        <form onSubmit={handleSubmit}>
          <input
            type="email"
            placeholder="Email"
            value={email}
            onChange={e => setEmail(e.target.value)}
            required
            autoFocus
          />
          {' '}
          <input
            type="password"
            placeholder="Password"
            value={password}
            onChange={e => setPassword(e.target.value)}
            required
          />
          {' '}
          <button type="submit" disabled={loading}>
            {loading ? 'Checking...' : 'Sign in'}
          </button>
        </form>
        {error && <p style={{ color: 'red' }}>{error}</p>}
      </div>
    )
  }

  const allowed = ALLOWED_ROLES[role].includes(session.user.app_metadata?.role)

  return (
    <>
      <div style={{ textAlign: 'right', padding: '8px' }}>
        <button onClick={() => supabase.auth.signOut()}>Sign out</button>
      </div>
      {allowed ? children : <p>This account does not have {role} access.</p>}
    </>
  )
}
