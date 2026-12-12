import { useState } from 'react'
import { Icon } from '../../components/ui'
import { Empty, Pill, Sel, fmtDate, fmtLong } from '../../components/adminBits'
import ActivityMap from './ActivityMap'

const go = h => { window.location.hash = h }

export default function AdminOverview({ data, error, retry, period, area, onPeriod, onArea }) {
  if (error) return <div className="d-card d-msg"><p role="alert">{error}</p><button className="btn primary small" onClick={retry}>Try again</button></div>
  if (!data) return <div className="d-card d-msg"><p role="status" className="d-spin">Loading…</p></div>
  const d = data, total = d.pipeline.reduce((n, p) => n + p[1], 0)
  return <>
    {d.alert?.count > 0 && <section className="a-alert" role="alert">
      <span className="a-sosbox" aria-hidden="true">SOS</span>
      <div><h2>{d.alert.count} Active SOS Alert{d.alert.count === 1 ? '' : 's'} Received by {d.apc.name}</h2><p>{d.alert.text}</p></div>
      <button className="a-redbtn" onClick={() => go('#/admin/sos')}><Icon n="visibility" />Open SOS Queue</button>
    </section>}

    <div className="a-welcome">
      <div><h2>Welcome back, {d.admin.firstName}</h2><p>{d.apc.name} · {fmtLong(d.date)} · {d.apc.workspace}</p></div>
      <div className="a-pills">
        <Sel label="Period" value={period} onChange={onPeriod} options={d.periods.map(p => [p, p])} />
        <Sel label="Area" value={area} onChange={onArea} options={d.areas.map(p => [p, p])} />
      </div>
    </div>

    <div className="a-stats">{d.stats.map(s => <article key={s.label} className="d-stat a-stat">
      <div><p>{s.label}</p><i className={s.tone}>{s.icon === 'sos' ? <b className="a-sosmark sm">SOS</b> : <Icon n={s.icon} />}</i></div>
      <strong className={s.hot ? 'hot' : ''}>{s.value}</strong><small className={`n-${s.noteTone}`}>{s.note}</small></article>)}</div>

    <div className="a-split">
      <ActivityMap map={d.map} apcName={d.apc.name} />
      <section className="d-card a-pad a-pipe">
        <div className="a-head"><h2>Request Pipeline</h2><span className="mono mut">{total} total</span></div>
        <ul>{d.pipeline.map(([l, n, t]) => <li key={l}><span>{l}</span><b className={`a-count ${t}`}>{n}</b></li>)}</ul>
        <button className="a-redbtn block" onClick={() => go('#/admin/requests')}>View all requests<Icon n="arrow_forward" /></button>
      </section>
    </div>

    <section className="d-card">
      <div className="d-card-head row"><h2>Recent Assistance Requests</h2><a className="a-link" href="#/admin/requests">Open full queue <span aria-hidden="true">→</span></a></div>
      <div className="d-scroll"><table className="d-table a-table">
        <thead><tr><th>Request ID</th><th>Beneficiary</th><th>Category</th><th>Location</th><th>Priority</th><th>Date Received</th><th>Status</th><th className="end">Action</th></tr></thead>
        <tbody>{d.recent.map(r => <tr key={r.id}>
          <td data-l="Request ID"><span className="mono d-id">{r.id}</span></td>
          <td data-l="Beneficiary"><b className="a-name">{r.beneficiary}</b></td>
          <td data-l="Category">{r.category}</td><td data-l="Location">{r.location}</td>
          <td data-l="Priority"><Pill k={r.priority} /></td><td data-l="Date Received" className="mut">{fmtDate(r.date)}</td>
          <td data-l="Status"><Pill k={r.status} /></td>
          <td data-l="Action" className="end"><a className="a-link" href={`#/admin/requests/${r.id}`}>{r.status === 'new' || r.status === 'review' ? 'Review' : 'View'}</a></td>
        </tr>)}
        {!d.recent.length && <Empty cols={8}>No assistance requests received yet.</Empty>}</tbody>
      </table></div>
    </section>

    <div className="a-split rev">
      <div className="a-col">
        <section className="d-card a-pad">
          <div className="a-head"><h2>SOS Alerts Received</h2><span className="a-tag">APC Triage</span></div>
          <div className="a-duo"><div><span>Active Now</span><b className="red">{d.sos.active}</b></div><div className="pink"><span>This Month</span><b className="red">{d.sos.month}</b></div></div>
          <p className="a-txt">Triaged by {d.apc.name} to dispatch donation requests to local organizations.</p>
          <a className="a-link" href="#/admin/sos">Open SOS Triage Queue <span aria-hidden="true">→</span></a>
        </section>
        <section className="d-card a-pad">
          <div className="a-head"><h2>Emergency Calls Received</h2><span className="a-tag">Call Log</span></div>
          <div className="a-duo"><div><span>Total ({d.calls.year})</span><b>{d.calls.total}</b></div><div className="peach"><span>This Month</span><b className="brown">{d.calls.month}</b></div></div>
          <a className="a-link" href="#/admin/sos">View SOS &amp; Emergency Call Logs <span aria-hidden="true">→</span></a>
        </section>
      </div>
      <section className="d-card a-pad">
        <div className="a-head start"><div><h2>Local Donation Availability</h2><p className="a-txt">Coordinated across {d.donations.orgs} active organizations in {d.apc.name} (reported stock)</p></div><span className="a-txt">Updated {d.donations.updated}</span></div>
        {!d.donations.items.length && <p className="a-box">No stock reported by active organizations yet.</p>}
        <div className="a-don">{d.donations.items.map(i => <div key={i.name}><p><span>{i.name}</span><b>{i.qty}</b></p><i className={i.tone}><u style={{ width: `${Math.min(100, Math.max(0, i.pct))}%` }} /></i></div>)}</div>
      </section>
    </div>
  </>
}
