// APC Admin dashboard API (INQAD backend, see API_DOCUMENTATION.md §10). Data is scoped to the signed-in admin's APC.
import { call, signOut } from './dashboardService'
import { API_URL } from '../config/api'
const qs = p => { const s = new URLSearchParams(Object.entries(p || {}).filter(([, v]) => v !== undefined && v !== null && v !== '')).toString(); return s ? `?${s}` : '' }
const id = v => encodeURIComponent(v)

export const getAdminOverview = params => call(`/admin/dashboard${qs(params)}`)
export const getAdminRequests = () => call('/admin/requests')
export const assignRequest = (ref, organizationId) => call(`/admin/requests/${id(ref)}/assign`, 'POST', { organizationId })
// status: new | review | accepted | fulfilled | declined
export const setRequestStatus = (ref, status) => call(`/admin/requests/${id(ref)}/status`, 'PATCH', { status })
export const getAdminBeneficiaries = () => call('/admin/beneficiaries')
export const updateBeneficiaryStatus = (ref, status) => call(`/admin/beneficiaries/${id(ref)}/status`, 'PATCH', { status })

export const getAdminOrganizations = () => call('/admin/organizations')
// Pending registration decision. note is required when rejecting.
export const decideVerification = (ref, decision, note) => call(`/admin/organizations/verifications/${id(ref)}/decision`, 'POST', { decision, note })
// Reviewed organization: status active | suspended | rejected (note required unless active)
export const setOrganizationStatus = (ref, status, note) => call(`/admin/organizations/${id(ref)}/status`, 'PATCH', { status, note })
// Opens a submitted legal document (cookie-authenticated GET).
export const documentUrl = (orgRef, kind) => `${API_URL}/admin/organizations/${id(orgRef)}/documents/${id(kind)}?inline=true`

export const getAdminDonations = () => call('/admin/donations')
export const getAdminSos = () => call('/admin/sos')
export const createDonationRequest = ref => call(`/admin/sos/${id(ref)}/donation-request`, 'POST')
export const resolveSos = ref => call(`/admin/sos/${id(ref)}/resolve`, 'POST')
export const getAdminStatistics = params => call(`/admin/statistics${qs(params)}`)
export const reportExportUrl = (format, params) => `${API_URL}/admin/reports/export${qs({ format, ...params })}`
export const getAdminSettings = () => call('/admin/settings')
export const saveAdminSettings = body => call('/admin/settings', 'PUT', body)
export const addStaff = body => call('/admin/staff', 'POST', body)
export const publishNews = body => call('/admin/news', 'POST', body)
export { signOut }
