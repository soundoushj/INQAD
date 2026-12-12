import { useEffect, useState } from 'react'
import { Icon } from '../../components/ui'
import { Empty, Kpis, Loading, Location, Pill, fmtDate } from '../../components/adminBits'
import { getAdminSos, createDonationRequest, resolveSos } from '../../services/adminService'

export default function AdminSos({ notify, onChange }) {
  const [d, setD] = useState(null)
  const [error, setError] = useState('')
  const [busy, setBusy] = useState('')
  const [mapId, setMapId] = useState(null)
  const load = () => { setError(''); return getAdminSos().then(setD).catch(e => setError(e.message)) }
  useEffect(() => { load() }, [])
  if (!d) return <Loading error={error} retry={load} />
  const run = async (key, fn, done) => {
    setBusy(key)
    try { const r = await fn(); done(r); await load(); onChange?.() } catch (e) { notify(e.message) }
    setBusy('')
  }
  const create = a => run(`c${a.id}`, () => createDonationRequest(a.id), r => notify(`Assistance request ${r.request || ''} created from ${a.id}. Assign it in Assistance Requests.`))
  const resolve = a => { if (window.confirm(`Close ${a.id} as resolved without creating an assistance request?`)) run(`r${a.id}`, () => resolveSos(a.id), () => notify(`${a.id} closed as resolved.`)) }
  return <>
    <section className={`a-alert tall${d.alert.count ? '' : ' calm'}`} role={d.alert.count ? 'alert' : 'status'}><span className="a-sosbox" aria-hidden="true">SOS</span>
      <div><h2>{d.alert.count} Active SOS Alert{d.alert.count === 1 ? '' : 's'} Received by {d.apc || 'your APC'}</h2><p>{d.alert.text}</p></div>
      <a className="a-redbtn" href="#/admin/requests"><Icon n="assignment" />View Assistance Requests</a></section>
    <Kpis stats={d.stats} />
    <section className="d-card a-pad">
      <h2 className="a-h2">Incoming SOS Alerts Queue</h2><p className="a-txt">Immediate life-safety alerts with GPS coordinates and offline mesh relay status.</p>
      {d.queue.length ? <div className="a-queue">{d.queue.map((a, i) => <article key={a.id} className={i === 0 ? 'hot' : ''}>
        <div><span className="mono">{a.id} · {a.age}</span>{a.channel === 'mesh' ? <span className="a-pill mesh">Mesh Relay</span> : <Pill k="review">Direct GPS</Pill>}</div>
        <h3>{a.who} — {a.place}</h3><p>{a.text}</p>
        {mapId === a.id && <Location lat={a.lat} lng={a.lng} type="sos" id={a.id} />}
        <footer><span className="mono">{a.coords}</span>
          <span className="a-qbtns">
            {a.lat != null && <button className="a-upd sm" aria-expanded={mapId === a.id} onClick={() => setMapId(mapId === a.id ? null : a.id)}><Icon n="map" />{mapId === a.id ? 'Hide map' : 'Show map'}</button>}
            <button className="a-upd sm" disabled={!!busy} onClick={() => resolve(a)}>{busy === `r${a.id}` ? 'Closing…' : 'Resolve'}</button>
            <button className="a-redbtn sm" disabled={!!busy} onClick={() => create(a)}>{busy === `c${a.id}` ? 'Creating…' : 'Create Donation Request'}</button>
          </span></footer></article>)}</div>
        : <p className="a-box a-gap">No SOS alerts are waiting for triage.</p>}
    </section>
    <div className="a-eq">
      <section className="d-card a-pad"><div className="a-head"><h2 className="a-h2">Recent SOS Alerts</h2><span className="a-tag pink">APC Triage</span></div>
        <div className="d-scroll"><table className="d-table a-table slim"><thead><tr><th>Alert ID</th><th>Date &amp; Time</th><th>Location</th><th>Beneficiary</th><th>Category</th><th className="end">Status</th></tr></thead>
          <tbody>{d.alerts.map(a => <tr key={a.id}><td data-l="Alert ID"><span className={`mono d-id${a.active ? ' hot' : ''}`}>{a.id}</span></td><td data-l="Date & Time">{fmtDate(a.date)}</td><td data-l="Location">{a.location}</td>
            <td data-l="Beneficiary">{a.beneficiary !== '—' ? <a className="mono a-link" href={`#/admin/beneficiaries/${a.beneficiary}`}>{a.beneficiary}</a> : <span className="mono">—</span>}</td><td data-l="Category">{a.category}</td>
            <td data-l="Status" className="end"><Pill k={a.active ? 'new' : a.status}>{a.active ? 'Active' : undefined}</Pill></td></tr>)}
            {!d.alerts.length && <Empty cols={6}>No SOS alerts received yet.</Empty>}</tbody></table></div></section>
      <section className="d-card a-pad"><div className="a-head"><h2 className="a-h2">Emergency Calls Received</h2><span className="a-tag">Call Log</span></div>
        <div className="d-scroll"><table className="d-table a-table slim"><thead><tr><th>Call ID</th><th>Date &amp; Time</th><th>Location</th><th>Beneficiary ID</th><th>Target Service</th></tr></thead>
          <tbody>{d.calls.map(c => <tr key={c.id}><td data-l="Call ID"><span className="mono d-id">{c.id}</span></td><td data-l="Date & Time">{fmtDate(c.date)}</td><td data-l="Location">{c.location}</td><td data-l="Beneficiary ID"><span className="mono">{c.beneficiary}</span></td><td data-l="Target Service">{c.service}</td></tr>)}
            {!d.calls.length && <Empty cols={5}>No emergency calls logged yet.</Empty>}</tbody></table></div></section>
    </div>
  </>
}
