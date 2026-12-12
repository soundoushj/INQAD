import { useEffect, useState } from 'react'
import { Empty, Loading, Location, Pill, SearchBox, Sel, fmtDate, statusLabel } from '../../components/adminBits'
import { getAdminRequests, assignRequest, setRequestStatus } from '../../services/adminService'

const statuses = ['new', 'review', 'accepted', 'sent', 'partial', 'fulfilled', 'declined']
const action = s => s === 'new' || s === 'review' ? 'Review' : s === 'accepted' || s === 'sent' || s === 'partial' ? 'Track' : 'View'
const canAssign = s => s !== 'fulfilled' && s !== 'declined'
// APC-side status changes allowed by the backend (PATCH /admin/requests/:id/status)
const moves = { new: ['review', 'accepted', 'declined'], review: ['accepted', 'declined'], accepted: ['review', 'declined'], sent: ['fulfilled'], partial: ['fulfilled'], declined: ['review'], fulfilled: [] }
const moveLabel = { review: 'Mark Under Review', accepted: 'Approve', declined: 'Decline', fulfilled: 'Mark Fulfilled' }
const asgLabel = { awaiting: 'Awaiting reply', accepted: 'Accepted', declined: 'Declined', delivered: 'Delivered', partial: 'Partially delivered' }
const asgTone = { awaiting: 'pending', accepted: 'accepted', declined: 'rejected', delivered: 'fulfilled', partial: 'partial' }

export default function AdminRequests({ notify, initialQuery = '', initialId = '', onChange }) {
  const [d, setD] = useState(null)
  const [error, setError] = useState('')
  const [q, setQ] = useState(initialQuery), [st, setSt] = useState('all'), [pr, setPr] = useState('all'), [ar, setAr] = useState('all')
  const [selId, setSelId] = useState(null), [org, setOrg] = useState(null), [busy, setBusy] = useState('')
  const load = (keep) => { setError(''); return getAdminRequests().then(x => { setD(x); setSelId(id => keep && id ? id : x.requests.find(r => r.id === initialId)?.id || x.requests[0]?.id || null) }).catch(e => setError(e.message)) }
  useEffect(() => { load() }, [])
  useEffect(() => setOrg(null), [selId])
  if (!d) return <Loading error={error} retry={() => load()} />

  const needle = q.trim().toLowerCase()
  const rows = d.requests.filter(r => (st === 'all' || r.status === st) && (pr === 'all' || r.priority === pr) && (ar === 'all' || r.area === ar)
    && (!needle || r.id.toLowerCase().includes(needle) || r.beneficiary.toLowerCase().includes(needle) || (r.category || '').toLowerCase().includes(needle)))
  const cur = d.requests.find(r => r.id === selId)
  const orgs = cur?.organizations || [], chosen = orgs.find(o => o.id === org) || orgs[0]
  const sentTo = id => cur?.assignments?.find(a => a.organizationId === id && a.status !== 'declined')
  const run = async (key, fn, msg) => {
    setBusy(key)
    try { await fn(); notify(msg); await load(true); onChange?.() } catch (e) { notify(e.message) }
    setBusy('')
  }
  const send = () => run('assign', () => assignRequest(cur.id, chosen.id), `Request ${cur.id} sent to ${chosen.name}.`)
  const move = s => run(s, () => setRequestStatus(cur.id, s), `Request ${cur.id} marked ${statusLabel[s].toLowerCase()}.`)

  return <>
    <div className="a-mini">{d.summary.map(([l, n, t]) => <article key={l}><p className={t}>{l}</p><strong>{n}</strong></article>)}</div>
    <section className="d-card a-filterbar">
      <SearchBox value={q} onChange={setQ} placeholder="Search by Request ID, beneficiary or category…" />
      <Sel label="Status" value={st} onChange={setSt} options={[['all', 'All Statuses'], ...statuses.map(s => [s, statusLabel[s]])]} />
      <Sel label="Priority" value={pr} onChange={setPr} options={[['all', 'All Priorities'], ['urgent', 'Urgent'], ['high', 'High'], ['standard', 'Standard']]} />
      <Sel label="Area" value={ar} onChange={setAr} options={[['all', 'All Areas'], ...(d.areas || []).map(a => [a, a])]} />
    </section>
    <div className="a-two">
      <section className="d-card"><div className="d-scroll"><table className="d-table a-table">
        <thead><tr><th>ID</th><th>Beneficiary</th><th>Category &amp; Items</th><th>People</th><th>Area</th><th>Status</th><th className="end">Action</th></tr></thead>
        <tbody>{rows.map(r => <tr key={r.id} className={r.id === selId ? 'sel' : ''}>
          <td data-l="ID"><span className={`mono d-id${r.priority === 'urgent' && (r.status === 'new' || r.status === 'review') ? ' hot' : ''}`}>{r.id}</span></td>
          <td data-l="Beneficiary"><b className="a-name">{r.beneficiary}</b></td>
          <td data-l="Category & Items">{r.category}{r.items && r.items !== r.category ? ` (${r.items})` : ''}</td>
          <td data-l="People">{r.people}</td><td data-l="Area">{r.area}</td>
          <td data-l="Status"><Pill k={r.status} /></td>
          <td data-l="Action" className="end">{r.id === selId ? <span className="a-link on">Inspecting</span> : <button className="a-link" onClick={() => setSelId(r.id)}>{action(r.status)}</button>}</td>
        </tr>)}
        {!rows.length && <Empty cols={7}>{d.requests.length ? 'No requests match these filters.' : 'No assistance requests have been received yet.'}</Empty>}</tbody>
      </table></div></section>

      {cur && <aside className="d-card a-pad a-detail" aria-label="Request details">
        <div className="a-badges"><span className="mono">{cur.id}</span><Pill k={cur.priority} /><Pill k={cur.status} /></div>
        <h2>{cur.beneficiary} · {cur.people} {cur.people === 1 ? 'person' : 'people'}</h2>
        <p className="a-txt">{cur.area} · {cur.phone !== '—' ? <a className="mono" href={`tel:${cur.phone}`}>{cur.phone}</a> : 'No phone'} · {fmtDate(cur.date, true)}</p>
        <hr />
        <h3>Requested Assistance</h3><p className="a-box">{cur.requested}</p>
        <h3 className="a-gap">Location</h3><Location lat={cur.lat} lng={cur.lng} type="requests" id={cur.id} />
        {!!moves[cur.status]?.length && <div className="a-moves" role="group" aria-label="Change request status">{moves[cur.status].map(s =>
          <button key={s} className={s === 'declined' ? 'a-upd danger' : 'a-upd'} disabled={!!busy} onClick={() => move(s)}>{busy === s ? 'Saving…' : moveLabel[s]}</button>)}</div>}
        {!!cur.assignments?.length && <><hr /><h3>Sent to Organizations</h3>
          <ul className="a-hist">{cur.assignments.map(a => <li key={a.id}><span><b>{a.organization}</b> <span className="mono mut">{a.id}</span>
            {a.reason ? <small className="a-reason">{a.reason}</small> : null}{a.delivered ? <small className="a-reason">{a.delivered} units delivered</small> : null}</span>
            <Pill k={asgTone[a.status]}>{asgLabel[a.status] || a.status}</Pill></li>)}</ul></>}
        <hr />
        {canAssign(cur.status) ? <>
          <div className="a-head"><h3>Assign Local Organization</h3>{orgs.some(o => o.match) && <span className="a-ok">Matching stock available</span>}</div>
          {orgs.length ? orgs.map(o => { const on = o.id === chosen.id, sent = sentTo(o.id); return <div key={o.id} className={`a-org${on ? ' on' : ''}`}>
            <button type="button" className="a-orgbtn" aria-pressed={on} onClick={() => setOrg(o.id)}><span>{o.name}</span>{o.fulfillment != null ? <em>{o.fulfillment}% fulfillment</em> : o.right ? <small>{o.right}</small> : null}</button>
            <p>{o.details}</p>
            {on && (sent ? <p className="a-ok">Already sent · {asgLabel[sent.status]}</p>
              : <button className="a-redbtn block" disabled={!!busy} onClick={send}>{busy === 'assign' ? 'Sending…' : `Send Request to ${o.name}`}</button>)}</div> })
            : <p className="a-box">No approved organization is registered in your APC yet. Approve associations in Organizations first.</p>}
        </> : <p className="a-box">This request is {statusLabel[cur.status].toLowerCase()}; no further assignment is needed.</p>}
      </aside>}
    </div>
  </>
}
