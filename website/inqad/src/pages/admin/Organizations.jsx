import { useEffect, useState } from 'react'
import { Icon } from '../../components/ui'
import { Empty, HeaderSlot, Loading, Pill, SearchBox, fmtDay, fmtDate } from '../../components/adminBits'
import { getAdminOrganizations, decideVerification, setOrganizationStatus, documentUrl } from '../../services/adminService'

const go = h => { window.location.hash = h }
const filters = [['all', 'All'], ['active', 'Active'], ['pending', 'Pending'], ['suspended', 'Suspended'], ['rejected', 'Rejected']]
const docTone = { verified: 'verified', rejected: 'rejected', pending: 'pending' }
const docLabel = { verified: 'Verified', rejected: 'Rejected', pending: 'Awaiting review' }
const kb = n => n ? (n < 1048576 ? `${Math.max(1, Math.round(n / 1024))} KB` : `${(n / 1048576).toFixed(1)} MB`) : ''

const Docs = ({ orgId, docs }) => docs?.length
  ? <ul className="a-docs">{docs.map((x, i) => <li key={x.kind}>
    <span className="a-docn"><b>{i + 1}. {x.name}</b><small className="mono">{[x.filename, kb(x.size)].filter(Boolean).join(' · ')}</small></span>
    <span className="a-doca"><Pill k={docTone[x.status] || 'pending'}>{docLabel[x.status] || x.status}</Pill>
      <a className="a-upd sm" href={documentUrl(orgId, x.kind)} target="_blank" rel="noreferrer"><Icon n="open_in_new" />Open</a></span></li>)}</ul>
  : <p className="a-box">No documents on file.</p>

export default function AdminOrganizations({ notify, slot, onChange }) {
  const [d, setD] = useState(null)
  const [error, setError] = useState('')
  const [f, setF] = useState('all'), [q, setQ] = useState('')
  const [selId, setSelId] = useState(null), [verId, setVerId] = useState(null)
  const [note, setNote] = useState(''), [noteErr, setNoteErr] = useState(''), [busy, setBusy] = useState('')
  const [sNote, setSNote] = useState(''), [sErr, setSErr] = useState(''), [suspending, setSuspending] = useState(false)
  const load = keep => { setError(''); return getAdminOrganizations().then(x => {
    setD(x)
    setSelId(id => keep && x.organizations.some(o => o.id === id) ? id : x.organizations[0]?.id || null)
    setVerId(id => keep && x.verifications.some(v => v.id === id) ? id : x.verifications[0]?.id || null)
  }).catch(e => setError(e.message)) }
  useEffect(() => { load() }, [])
  useEffect(() => { setNote(''); setNoteErr('') }, [verId])
  useEffect(() => { setSNote(''); setSErr(''); setSuspending(false) }, [selId])
  if (!d) return <Loading error={error} retry={() => load()} />

  const needle = q.trim().toLowerCase()
  const rows = d.organizations.filter(o => (f === 'all' || o.status === f) && (!needle || `${o.id} ${o.name} ${o.contact} ${o.location}`.toLowerCase().includes(needle)))
  const cur = d.organizations.find(o => o.id === selId)
  const ver = d.verifications.find(v => v.id === verId)
  const count = k => d.organizations.filter(o => k === 'all' || o.status === k).length
  const review = o => { setSelId(o.id); if (o.verificationId) { setVerId(o.verificationId); setTimeout(() => document.getElementById('a-verify')?.scrollIntoView({ behavior: 'smooth' }), 0) } }
  const after = async msg => { notify(msg); await load(true); onChange?.() }

  const decide = async decision => {
    if (decision === 'reject' && note.trim().length < 5) return setNoteErr('Enter the reason for rejecting this organization (at least 5 characters).')
    setNoteErr(''); setBusy(decision)
    try { await decideVerification(ver.id, decision, note.trim()); await after(`${ver.name} ${decision === 'approve' ? 'approved — the association can now sign in' : 'rejected'}.`) }
    catch (e) { notify(e.message) }
    setBusy('')
  }
  const setStatus = async status => {
    if (status === 'suspended' && sNote.trim().length < 5) return setSErr('Enter the reason for suspending this organization (at least 5 characters).')
    setSErr(''); setBusy(status)
    try { await setOrganizationStatus(cur.id, status, status === 'active' ? '' : sNote.trim()); await after(`${cur.name} ${status === 'active' ? 'is active again' : 'suspended and signed out'}.`) }
    catch (e) { notify(e.message) }
    setBusy('')
  }

  return <>
    <HeaderSlot slot={slot}><a className="a-redbtn" href="#/sign-up"><Icon n="add_business" />Register Organization</a></HeaderSlot>
    <div className="a-mini four">{d.stats.map(([l, n, t]) => <article key={l}><p className={t}>{l}</p><strong>{n}</strong></article>)}</div>
    <section className="d-card a-filterbar">
      <SearchBox value={q} onChange={setQ} placeholder="Search by name, ID, contact or commune…" />
      <div className="d-filters" role="group" aria-label="Filter by status">{filters.map(([k, l]) => <button key={k} aria-pressed={f === k} onClick={() => setF(k)}>{l} <span className="a-chipn">{count(k)}</span></button>)}</div>
    </section>
    <div className="a-two">
      <section className="d-card"><div className="d-scroll"><table className="d-table a-table">
        <thead><tr><th>ID</th><th>Organization</th><th>Contact</th><th>Location</th><th>Categories</th><th>Status</th><th className="end">Action</th></tr></thead>
        <tbody>{rows.map(o => <tr key={o.id} className={o.id === selId ? 'sel' : ''}>
          <td data-l="ID"><span className="mono d-id">{o.id}</span></td><td data-l="Organization"><b className="a-name">{o.name}</b></td>
          <td data-l="Contact">{o.contact}</td><td data-l="Location">{o.location}</td><td data-l="Categories">{o.categories}</td>
          <td data-l="Status"><Pill k={o.status} /></td>
          <td data-l="Action" className="end">{o.status === 'pending' ? <button className="a-link" onClick={() => review(o)}>Review</button>
            : o.id === selId ? <span className="a-link on">Viewing</span> : <button className="a-link" onClick={() => setSelId(o.id)}>View</button>}</td>
        </tr>)}
        {!rows.length && <Empty cols={7}>{d.organizations.length ? 'No organizations match these filters.' : 'No association has registered in your APC yet.'}</Empty>}</tbody>
      </table></div></section>

      {cur && <aside className="d-card a-pad a-detail" aria-label="Organization details">
        <div className="a-head start"><h2>{cur.name}</h2><Pill k={cur.status} /></div>
        <p className="a-sub mono">{[cur.id, cur.reg, cur.phone].filter(Boolean).join(' · ')}</p>
        {(cur.email || cur.address) && <p className="a-txt">{[cur.email, cur.address, cur.location && cur.wilaya ? `${cur.location}, ${cur.wilaya}` : cur.location].filter(Boolean).join(' · ')}</p>}
        {cur.registered && <p className="a-txt">Registered {fmtDay(cur.registered)}{cur.decidedAt ? ` · Last decision ${fmtDate(cur.decidedAt, true)}` : ''}</p>}
        {cur.decisionNote && cur.status !== 'active' && <p className="a-box a-warnbox"><b>Reason:</b> {cur.decisionNote}</p>}
        <hr />
        <h3>Legal Documents</h3><Docs orgId={cur.id} docs={cur.documents} />
        <hr />
        <h3>Reported Donation Availability</h3>
        {cur.stock?.length ? <div className="a-stock">{cur.stock.map(([n, q], i) => <div key={n + i}><span>{n}</span><b>{q}</b></div>)}</div> : <p className="a-box">No stock reported.</p>}
        {cur.cooperation && <><hr /><h3>Cooperation Summary</h3><p className="a-txt">{cur.cooperation}</p></>}
        {cur.status === 'pending' && <div className="a-btns"><button className="a-redbtn" onClick={() => review(cur)}><Icon n="fact_check" />Review Registration</button></div>}
        {cur.status === 'active' && <>
          <div className="a-btns"><button className="a-redbtn" onClick={() => go('#/admin/requests')}>Send Assistance Request</button><button className="a-upd" onClick={() => go('#/admin/donations')}>View Donations</button></div>
          {suspending ? <div className="a-gap">
            <label className="a-lbl" htmlFor="a-snote">Suspension reason (sent to the association)</label>
            <input id="a-snote" className="a-input" value={sNote} aria-invalid={!!sErr} placeholder="e.g. Documents under audit" onChange={e => { setSNote(e.target.value); setSErr('') }} />
            {sErr && <p className="a-err" role="alert">{sErr}</p>}
            <div className="a-btns end"><button className="a-upd" onClick={() => setSuspending(false)}>Cancel</button>
              <button className="a-reject" disabled={!!busy} onClick={() => setStatus('suspended')}><Icon n="block" />{busy === 'suspended' ? 'Suspending…' : 'Confirm Suspension'}</button></div>
          </div> : <button className="a-textbtn" onClick={() => setSuspending(true)}><Icon n="block" />Suspend organization</button>}
        </>}
        {(cur.status === 'suspended' || cur.status === 'rejected') && <div className="a-btns">
          <button className="a-approve" disabled={!!busy} onClick={() => setStatus('active')}><Icon n="check_circle" />{busy === 'active' ? 'Saving…' : cur.status === 'rejected' ? 'Approve Organization' : 'Reactivate Organization'}</button></div>}
      </aside>}
    </div>

    <section id="a-verify" className="a-verify">
      <div className="a-vhead"><div><h2>Organization Verification Requests</h2><p className="a-txt">Inspect submitted legal documents from newly registered associations and approve or reject their access.</p></div>
        <span className="a-pill review">{d.verifications.length} Pending Verification</span></div>
      {ver ? <div className="a-vgrid">
        <div className="a-vlist">{d.verifications.map(v => <button key={v.id} className={`a-vcard${v.id === verId ? ' on' : ''}`} aria-pressed={v.id === verId} onClick={() => setVerId(v.id)}>
          <span><b>{v.name}</b><Pill k="pending" /></span><span className="a-txt">{v.area} · Reg: {v.reg}</span><em>{v.received} / {v.required} Legal Documents Attached</em></button>)}</div>
        <section className="d-card a-pad a-dossier">
          <div className="a-head start"><span className="a-eyebrow">Verification Dossier · {ver.id}</span><span className="a-pill review">Pending APC Review</span></div>
          <h2>{ver.name}</h2><p className="a-txt">{ver.location} · Submitted {fmtDay(ver.submitted)}</p><hr />
          <dl className="a-reg">
            <div><dt>Registration Number</dt><dd className="mono">{ver.reg}</dd></div><div><dt>Association Type</dt><dd>{ver.type || '—'}</dd></div>
            <div><dt>Registration Date</dt><dd>{ver.regDate ? fmtDay(ver.regDate) : '—'}</dd></div><div><dt>Field of Activity</dt><dd>{ver.activity || '—'}</dd></div>
            <div><dt>President</dt><dd>{ver.president || '—'}</dd></div><div><dt>Legal Representative</dt><dd>{ver.legalRep || '—'}</dd></div>
            <div><dt>Official Email</dt><dd>{ver.email ? <a href={`mailto:${ver.email}`}>{ver.email}</a> : '—'}</dd></div><div><dt>Official Phone</dt><dd className="mono">{ver.phone ? <a href={`tel:${ver.phone}`}>{ver.phone}</a> : '—'}</dd></div>
            <div className="full"><dt>Headquarters Address</dt><dd>{ver.address || '—'}</dd></div></dl>
          <h3>Submitted Legal Documents ({ver.received} / {ver.required})</h3>
          <Docs orgId={ver.orgId} docs={ver.documents} />
          <hr />
          <label className="a-lbl" htmlFor="a-note">APC Decision Note / Rejection Reason</label>
          <input id="a-note" className="a-input" value={note} aria-invalid={!!noteErr} placeholder="Optional approval note or mandatory reason if rejecting…" onChange={e => { setNote(e.target.value); setNoteErr('') }} />
          {noteErr && <p className="a-err" role="alert">{noteErr}</p>}
          <div className="a-btns end"><button className="a-reject" disabled={!!busy} onClick={() => decide('reject')}><Icon n="cancel" />{busy === 'reject' ? 'Rejecting…' : 'Reject with Reason'}</button>
            <button className="a-approve" disabled={!!busy} onClick={() => decide('approve')}><Icon n="check_circle" />{busy === 'approve' ? 'Approving…' : 'Approve Organization'}</button></div>
        </section>
      </div> : <div className="d-card d-msg"><p role="status">No organizations are waiting for verification.</p></div>}
    </section>
  </>
}
