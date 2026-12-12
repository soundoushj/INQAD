// Organization (association) dashboard API (INQAD backend, see API_DOCUMENTATION.md §9).
import { API_URL } from '../config/api'

export async function call(path, method = 'GET', body) {
  const res = await fetch(`${API_URL}${path}`, {
    method, credentials: 'include',
    ...(body && { headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) }),
  }).catch(() => { throw new Error('Could not reach the server. Check your connection and try again.') })
  if (res.status === 401) { window.location.hash = '#/login'; throw new Error('Your session has expired. Please sign in again.') }
  const data = await res.json().catch(() => ({}))
  if (!res.ok) throw new Error(data.message || 'The request failed. Please try again.')
  return data
}

// GET /organization/dashboard -> { organization, depots, resources[], profile, accreditation[], stats, requests[{id,apc,zone,detail,priority?,item,sentAt,status,stage,delivered,reason?}] }
export const getDashboard = () => call('/organization/dashboard')
// POST /organization/requests/:id/respond { decision: 'accept' | 'decline', reason? }
export const respondToRequest = (id, decision, reason) => call(`/organization/requests/${encodeURIComponent(id)}/respond`, 'POST', { decision, ...(reason ? { reason } : {}) })
// POST /organization/requests/:id/fulfill { delivered_units, partial }
export const fulfillRequest = (id, deliveredUnits, partial) => call(`/organization/requests/${encodeURIComponent(id)}/fulfill`, 'POST', { delivered_units: deliveredUnits, partial })
// POST /auth/logout
export const signOut = () => call('/auth/logout', 'POST').catch(() => {})
// POST /organization/resources { name, category, status, quantity, unit, depot, expiry?, notes? } -> { resource }
export const createResource = body => call('/organization/resources', 'POST', body)
// POST /organization/resources/:id/adjust { delta } -> { resource: { id, units, status } }
export const adjustResource = (id, delta) => call(`/organization/resources/${encodeURIComponent(id)}/adjust`, 'POST', { delta })
// PUT /organization/profile { name, president, phone, email, address }
export const updateProfile = body => call('/organization/profile', 'PUT', body)
