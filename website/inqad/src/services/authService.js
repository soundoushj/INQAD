// Authentication API (INQAD backend, see API_DOCUMENTATION.md §1).
import { API_URL } from '../config/api'

async function post(path, body, form) {
  const res = await fetch(`${API_URL}${path}`, {
    method: 'POST', credentials: 'include',
    ...(form ? { body } : { headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) }),
  }).catch(() => { throw new Error('Could not reach the server. Check your connection and try again.') })
  const data = await res.json().catch(() => ({}))
  if (!res.ok) throw new Error(data.message || 'The request failed. Please try again.')
  return data
}

// role: 'association' | 'apc'
export const login = ({ email, password, remember, role }) => post('/auth/login', { email, password, remember, role, client: 'web' })
export const requestPasswordReset = email => post('/auth/password-reset', { email })
// Completes the emailed link: #/reset-password?token=…
export const confirmPasswordReset = (token, newPassword) => post('/auth/password-reset/confirm', { token, new_password: newPassword })

// Association registration: multipart/form-data (fields + 5 files). Response: { reference }.
export const registerAssociation = ({ info, account, documents }) => {
  const fd = new FormData()
  Object.entries({ ...info, ...account }).forEach(([k, v]) => fd.append(k, v))
  Object.entries(documents).forEach(([k, f]) => fd.append(k, f, f.name))
  return post('/auth/register-association', fd, true)
}
