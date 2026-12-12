import { useState } from 'react'
import { Icon } from './ui'

const labels = { awaiting: 'Awaiting Acceptance', accepted: 'Accepted', declined: 'Declined' }
const reasons = ['Out of Stock', 'Insufficient quantity', 'Outside our coverage area', 'No transport available']
const fmt = iso => { const d = new Date(iso); return isNaN(d) ? '' : `${String(d.getDate()).padStart(2, '0')} ${d.toLocaleString('en', { month: 'short' })}, ${d.toTimeString().slice(0, 5)}` }

// Inline decline (with reason) and delivery forms so every action reaches the API with the data it needs.
function Respond({ r, busy, onRespond, onFulfill }) {
  const [mode, setMode] = useState(''), [reason, setReason] = useState(reasons[0]), [units, setUnits] = useState('')
  if (r.status === 'awaiting') return mode === 'decline'
    ? <div className="d-inline"><label className="sr" htmlFor={`rs-${r.id}`}>Decline reason</label>
      <select id={`rs-${r.id}`} value={reason} onChange={e => setReason(e.target.value)}>{reasons.map(x => <option key={x}>{x}</option>)}</select>
      <button className="d-decline" disabled={busy} onClick={() => onRespond(r.id, 'decline', reason)}>Confirm</button><button className="d-link" onClick={() => setMode('')}>Cancel</button></div>
    : <div className="d-resp"><button className="d-accept" disabled={busy} onClick={() => onRespond(r.id, 'accept')}>Accept</button><button className="d-decline" disabled={busy} onClick={() => setMode('decline')}>Decline</button></div>
  if (r.status === 'declined') return <span className="d-note">{r.reason || ''}</span>
  if (r.stage === 'delivered') return <span className="d-note ok">Delivered{r.delivered ? ` · ${r.delivered} units` : ''}</span>
  if (!onFulfill) return null
  const n = Math.max(0, parseInt(units, 10) || 0)
  return mode === 'deliver'
    ? <div className="d-inline"><label className="sr" htmlFor={`du-${r.id}`}>Units delivered</label>
      <input id={`du-${r.id}`} type="number" min="0" step="1" inputMode="numeric" placeholder="Units" value={units} onChange={e => setUnits(e.target.value)} />
      <button className="d-accept" disabled={busy} onClick={() => onFulfill(r.id, n, false)}>Delivered</button>
      <button className="d-decline" disabled={busy || !n} title="Record a partial delivery" onClick={() => onFulfill(r.id, n, true)}>Partial</button>
      <button className="d-link" onClick={() => setMode('')}>Cancel</button></div>
    : <span className="d-resp tight">{r.stage === 'partial' && <span className="d-note">{r.delivered} units so far</span>}
      <button className="d-inspect" disabled={busy} onClick={() => setMode('deliver')}><Icon n="local_shipping" />{r.stage === 'partial' ? 'Update Delivery' : 'Mark Delivered'}</button></span>
}

// variant "overview": 3 columns of detail + Inspect; "requests": adds Date Sent, Declined filter and delivery reporting
export default function RequestsTable({ rows, variant, onRespond, onFulfill, onInspect, busyId, title, text, children }) {
  const full = variant === 'requests'
  const filters = full ? ['all', 'awaiting', 'accepted', 'declined'] : ['all', 'awaiting', 'accepted']
  const [f, setF] = useState('all')
  const shown = f === 'all' ? rows : rows.filter(r => r.status === f)
  const pills = <div className="d-filters" role="group" aria-label="Filter requests">
    {filters.map(k => <button key={k} aria-pressed={f === k} onClick={() => setF(k)}>{k === 'all' ? `All (${rows.length})` : `${labels[k]} (${rows.filter(r => r.status === k).length})`}</button>)}
  </div>
  return <section className="d-card">
    <div className={`d-card-head${full ? ' row' : ''}`}>
      <div><h2>{title}</h2><p>{text}</p></div>
      {pills}
    </div>
    <div className="d-scroll"><table className="d-table">
      <thead><tr><th>Request ID</th><th>APC Surface &amp; Zone</th><th>Specific Donation Requested</th>{full && <th>Date Sent</th>}<th>Status</th><th className="end">Response</th></tr></thead>
      <tbody>
        {shown.map(r => <tr key={r.id}>
          <td data-l="Request ID"><span className={`mono d-id${r.priority && r.status === 'awaiting' ? ' hot' : ''}`}>{r.id}</span></td>
          <td data-l="APC Surface & Zone"><strong>{r.apc} · {r.zone}</strong><span>{r.priority ? 'Priority Zone · ' : ''}{r.detail}</span></td>
          <td data-l="Donation">{r.item}</td>
          {full && <td data-l="Date Sent" className="mut">{fmt(r.sentAt)}</td>}
          <td data-l="Status"><span className={`d-badge ${r.status}`}>{r.stage === 'delivered' ? 'Delivered' : r.stage === 'partial' ? 'Partially Delivered' : labels[r.status]}</span></td>
          <td data-l="Response" className="end">{!full && r.status === 'accepted'
            ? <button className="d-inspect" onClick={onInspect}><Icon n="visibility" />Inspect</button>
            : <Respond r={r} busy={busyId === r.id} onRespond={onRespond} onFulfill={full ? onFulfill : null} />}</td>
        </tr>)}
        {!shown.length && <tr className="empty"><td colSpan={full ? 6 : 5}>{rows.length ? 'No requests match this filter.' : 'No donation requests have been sent to your association yet.'}</td></tr>}
      </tbody>
    </table></div>
    {children}
  </section>
}
