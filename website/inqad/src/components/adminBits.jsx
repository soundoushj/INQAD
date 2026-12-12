import { createPortal } from 'react-dom'
import { Icon } from './ui'
import MapView, { osmLink } from './MapView'
const M = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']
const parse = iso => { const d = new Date(iso); return isNaN(d) ? null : d }
const p2 = n => String(n).padStart(2, '0')
export const fmtDate = (iso, year) => { const d = parse(iso); return d ? `${p2(d.getDate())} ${M[d.getMonth()]}${year ? ` ${d.getFullYear()}` : ''}, ${p2(d.getHours())}:${p2(d.getMinutes())}` : '' }
export const fmtLong = iso => { const d = parse(iso); return d ? `${d.toLocaleString('en', { weekday: 'long' })}, ${d.getDate()} ${d.toLocaleString('en', { month: 'long' })} ${d.getFullYear()}` : '' }
export const fmtDay = iso => { const d = parse(iso); return d ? `${p2(d.getDate())} ${M[d.getMonth()]} ${d.getFullYear()}` : '' }
export const statusLabel = { new: 'New', review: 'Under Review', approved: 'Approved', sent: 'Sent to Org', accepted: 'Approved', partial: 'Partially Fulfilled', fulfilled: 'Fulfilled', declined: 'Declined', verified: 'Verified', pending: 'Pending', active: 'Active', rejected: 'Rejected', suspended: 'Suspended', available: 'Available', expiring: 'Expiring Soon', resolved: 'Resolved', converted: 'Converted', awaiting: 'Awaiting Reply', delivered: 'Delivered' }
export const priorityLabel = { urgent: 'Urgent', high: 'High', standard: 'Standard' }
export const Pill = ({ k, children }) => <span className={`a-pill ${k}`}>{children ?? statusLabel[k] ?? priorityLabel[k]}</span>
export const Sel = ({ label, value, onChange, options }) => <label className="a-sel"><span className="sr">{label}</span>
  <select value={value} onChange={e => onChange(e.target.value)}>{options.map(([v, l]) => <option key={v} value={v}>{l}</option>)}</select><Icon n="expand_more" /></label>
export const SearchBox = ({ value, onChange, placeholder, onSubmit }) => <form className="a-search" role="search" onSubmit={e => { e.preventDefault(); onSubmit?.() }}>
  <Icon n="search" /><input type="search" aria-label={placeholder} placeholder={placeholder} value={value} onChange={e => onChange(e.target.value)} /></form>
// Renders header buttons into the dashboard top bar (slot is the bar's action container element).
export const HeaderSlot = ({ slot, children }) => slot ? createPortal(children, slot) : null
export const Loading = ({ error, retry }) => error
  ? <div className="d-card d-msg"><p role="alert">{error}</p><button className="btn primary small" onClick={retry}>Try again</button></div>
  : <div className="d-card d-msg"><p role="status" className="d-spin">Loading…</p></div>
export const Kpis = ({ stats }) => <div className="a-kpis">{stats.map(([l, v, t, hot]) => <article key={l} className="d-card"><p className={t}>{l}</p><strong className={hot ? 'red' : ''}>{v}</strong></article>)}</div>
export const Empty = ({ cols, children }) => <tr className="empty"><td colSpan={cols}>{children}</td></tr>
const coords = (lat, lng) => `${Math.abs(lat).toFixed(4)}° ${lat >= 0 ? 'N' : 'S'}, ${Math.abs(lng).toFixed(4)}° ${lng >= 0 ? 'E' : 'W'}`
// Mini map + coordinates for one record (request, SOS, beneficiary).
export const Location = ({ lat, lng, type, id }) => Number.isFinite(lat) && Number.isFinite(lng)
  ? <div className="a-loc"><MapView className="a-minimap" pins={[{ id: id || 'loc', type, lat, lng }]} label="Location map" single={16} />
    <p><span className="mono">{coords(lat, lng)}</span><a className="a-link" href={osmLink(lat, lng)} target="_blank" rel="noreferrer">Open in OpenStreetMap ↗</a></p></div>
  : <p className="a-box">No GPS location was shared for this record.</p>
