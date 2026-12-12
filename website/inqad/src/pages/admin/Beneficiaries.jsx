import { useEffect, useState } from 'react'
import { Empty, Loading, Location, Pill, SearchBox, Sel, fmtDay } from '../../components/adminBits'
import { getAdminBeneficiaries, updateBeneficiaryStatus } from '../../services/adminService'

export default function AdminBeneficiaries({ notify, initialId = '' }) {
  const [d, setD] = useState(null)
  const [error, setError] = useState('')
  const [q, setQ] = useState(''), [ar, setAr] = useState('all'), [st, setSt] = useState('all')
  const [selId, setSelId] = useState(null), [edit, setEdit] = useState(false), [busy, setBusy] = useState(false)
  const load = () => { setError(''); getAdminBeneficiaries().then(x => { setD(x); setSelId(x.beneficiaries.find(b => b.id === initialId)?.id || x.beneficiaries[0]?.id || null) }).catch(e => setError(e.message)) }
  useEffect(load, [])
  useEffect(() => setEdit(false), [selId])
  if (!d) return <Loading error={error} retry={load} />

  const needle = q.trim().toLowerCase()
  const rows = d.beneficiaries.filter(b => (ar === 'all' || b.area === ar) && (st === 'all' || b.status === st) && (!needle || b.name.toLowerCase().includes(needle) || b.id.toLowerCase().includes(needle)))
  const cur = d.beneficiaries.find(b => b.id === selId)
  const setStatus = async (id, status) => {
    setBusy(true)
    try { await updateBeneficiaryStatus(id, status); setD(x => ({ ...x, beneficiaries: x.beneficiaries.map(b => b.id === id ? { ...b, status } : b) })); setEdit(false); notify(`Beneficiary ${id} marked ${status}.`) }
    catch (e) { notify(e.message) }
    setBusy(false)
  }
  const initials = n => n.split(/\s+/).map(w => w[0]).slice(0, 2).join('').toUpperCase()

  return <>
    <div className="a-bstats">{d.stats.map(([l, v, n, t]) => <article key={l} className="d-card"><p>{l}</p><strong>{v}</strong><small className={`n-${t}`}>{n}</small></article>)}</div>
    <section className="d-card a-filterbar b">
      <SearchBox value={q} onChange={setQ} placeholder="Search by beneficiary name or ID…" />
      <Sel label="Area" value={ar} onChange={setAr} options={[['all', 'All Areas'], ...(d.areas || []).map(a => [a, a])]} />
      <Sel label="Status" value={st} onChange={setSt} options={[['all', 'All Statuses'], ['verified', 'Verified'], ['pending', 'Pending']]} />
    </section>
    <div className="a-two">
      <section className="d-card"><div className="d-scroll"><table className="d-table a-table">
        <thead><tr><th>ID</th><th>Full Name</th><th>Phone</th><th>Family</th><th>Area</th><th>Status</th><th className="end">Action</th></tr></thead>
        <tbody>{rows.map(b => <tr key={b.id} className={b.id === selId ? 'sel' : ''}>
          <td data-l="ID"><span className="mono d-id">{b.id}</span></td><td data-l="Full Name"><b className="a-name">{b.name}</b></td>
          <td data-l="Phone"><span className="mono">{b.phone}</span></td><td data-l="Family">{b.family}</td><td data-l="Area">{b.area}</td>
          <td data-l="Status"><Pill k={b.status} /></td>
          <td data-l="Action" className="end">{b.id === selId ? <span className="a-link on">Viewing</span>
            : <button className="a-link" onClick={() => setSelId(b.id)}>{b.status === 'pending' ? 'Verify' : 'View'}</button>}</td>
        </tr>)}
        {!rows.length && <Empty cols={7}>{d.beneficiaries.length ? 'No beneficiaries match these filters.' : 'No beneficiaries are registered in your APC yet.'}</Empty>}</tbody>
      </table></div></section>

      {cur && <aside className="d-card a-pad a-detail" aria-label="Beneficiary details">
        <div className="a-who"><span aria-hidden="true">{initials(cur.name)}</span>
          <div><h2>{cur.name}</h2><p className="mono">{cur.id} · Registered {fmtDay(cur.registered)}</p></div><Pill k={cur.status} /></div>
        <hr />
        <div className="a-facts"><div><span>Household</span><b>{cur.household}</b></div><div><span>Location</span><b>{cur.location}</b></div></div>
        <h3>Registered Location</h3><Location lat={cur.lat} lng={cur.lng} type="beneficiaries" id={cur.id} />
        <h3 className="a-gap">Assistance History</h3>
        {cur.history.length ? <ul className="a-hist">{cur.history.map(h => <li key={h.ref}><a className="a-link" href={`#/admin/requests/${h.ref}`}>{h.ref}</a><span>{h.label}</span><Pill k={h.status} /></li>)}</ul> : <p className="a-txt">No assistance requests yet.</p>}
        <hr />
        <div className="a-head"><h3>SOS &amp; Call Records</h3><span className="a-tag">Historical Only</span></div>
        <p className="a-txt">{cur.records}</p>
        {edit ? <div className="d-filters" role="group" aria-label="New status">{['verified', 'pending'].map(s => <button key={s} aria-pressed={cur.status === s} disabled={busy} onClick={() => setStatus(cur.id, s)}>{s === 'verified' ? 'Verified' : 'Pending'}</button>)}<button onClick={() => setEdit(false)}>Cancel</button></div>
          : <button className="a-upd" onClick={() => setEdit(true)}>Update Status</button>}
      </aside>}
    </div>
  </>
}
