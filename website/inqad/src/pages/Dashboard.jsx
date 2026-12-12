import { useCallback, useEffect, useState } from 'react'
import { Icon } from '../components/ui'
import RequestsTable from '../components/RequestsTable'
import ResourcesPage from './ResourcesPage'
import AddResourcePage from './AddResourcePage'
import ProfilePage from './ProfilePage'
import { lowStockBelow } from '../config/dashboardOptions'
import { getDashboard, respondToRequest, fulfillRequest, signOut, createResource, adjustResource, updateProfile } from '../services/dashboardService'

const nav = [['overview', 'Overview', 'dashboard'], ['requests', 'APC Requests', 'assignment'], ['resources', 'Resources & Aid', 'inventory_2'], ['profile', 'Association Profile', 'account_balance']]

export default function Dashboard({ route, notify }) {
  const section = nav.find(n => n[0] === route.split('/')[2])?.[0] || 'overview'
  const adding = section === 'resources' && route.split('/')[3] === 'new'
  const [data, setData] = useState(null)
  const [error, setError] = useState('')
  const [busyId, setBusyId] = useState(null)
  const [open, setOpen] = useState(false)
  const load = useCallback(() => { setError(''); getDashboard().then(setData).catch(e => setError(e.message)) }, [])
  // Quiet re-sync after a successful change so stats, depots and statuses always match the server.
  const refresh = () => getDashboard().then(setData).catch(() => {})
  useEffect(load, [load])
  useEffect(() => setOpen(false), [section])

  const respond = async (id, decision, reason) => {
    setBusyId(id)
    try {
      await respondToRequest(id, decision, reason)
      setData(d => {
        const s = { ...d.stats }, k = decision === 'accept' ? 'accepted' : 'declined'
        s.awaiting = Math.max(0, s.awaiting - 1); s[k] += 1
        return { ...d, stats: s, requests: d.requests.map(r => r.id === id ? { ...r, status: k, stage: k, ...(reason ? { reason } : {}) } : r) }
      })
      notify(decision === 'accept' ? `Request ${id} accepted. Record the delivery in APC Requests once dispatched.` : `Request ${id} declined.`)
      refresh()
    } catch (e) { notify(e.message) }
    setBusyId(null)
  }
  const fulfill = async (id, units, partial) => {
    setBusyId(id)
    try { await fulfillRequest(id, units, partial); notify(partial ? `Partial delivery recorded for ${id}.` : `Request ${id} marked as delivered.`); await refresh() }
    catch (e) { notify(e.message) }
    setBusyId(null)
  }
  const derive = u => u <= 0 ? 'out' : u < lowStockBelow ? 'low' : 'in'
  const adjust = async (id, delta) => {
    setBusyId(id)
    try {
      const res = await adjustResource(id, delta)
      setData(d => ({ ...d, resources: d.resources.map(r => { if (r.id !== id) return r; const units = Math.max(0, r.units + delta); return { ...r, units, status: derive(units), ...(res.resource || {}) } }) }))
      refresh()
    } catch (e) { notify(e.message) }
    setBusyId(null)
  }
  const addResource = async v => {
    const res = await createResource(v)
    const r = { name: v.name, category: v.category, depot: v.depot, units: v.quantity, status: v.status, ...res.resource }
    setData(d => ({ ...d, resources: [...d.resources, r], depots: d.depots.includes(v.depot) ? d.depots : [...d.depots, v.depot].sort() }))
    notify('Resource added and shared with your APC.'); window.location.hash = '#/dashboard/resources'
    refresh()
  }
  const saveProfile = async v => {
    const res = await updateProfile(v)
    setData(d => ({ ...d, profile: { ...d.profile, ...v, ...(res.profile || {}) }, organization: { ...d.organization, name: v.name } }))
    notify('Profile saved.')
    refresh()
  }
  const out = async () => { await signOut(); window.location.hash = '#/login' }
  const org = data?.organization, s = data?.stats
  const titles = {
    overview: ['Association Overview', org ? `${org.name} · Assigned by ${org.apc}` : ''],
    requests: ['Donation Requests from APC', `Review specific donation requests sent by ${org?.apcName || 'your APC'} and accept or decline each assignment.`],
    resources: adding ? ['Add Relief Resource', `Register new donation stock so ${org?.apcName || 'your APC'} can include it in coordination planning.`] : ['Resources & Aid Inventory', `Manage available relief stock shared with ${org?.apcName || 'your APC'} for donation request planning.`],
    profile: ['Association Profile', `Verified humanitarian organization details and accreditation documents registered with ${org?.apcName || 'your APC'}.`],
  }
  const [h, sub] = titles[section]
  const stat = (label, value, note, icon, tone, cls = '') => <article className={`d-stat ${cls}`}><div><p>{label}</p><i className={tone}><Icon n={icon} /></i></div><strong>{value}</strong>{note}</article>
  const rows = data?.requests || []

  return <div className="d">
    <aside className={`d-side${open ? ' open' : ''}`}>
      <a className="d-brand" href="#/"><img src="/img/logo.png" alt="" /><span><b>INQAD <i lang="ar">إنقاذ</i></b><small>Association Portal</small></span></a>
      <nav aria-label="Dashboard">{nav.map(([k, l, ic]) => <a key={k} href={k === 'overview' ? '#/dashboard' : `#/dashboard/${k}`} aria-current={k === section ? 'page' : undefined}>
        <Icon n={ic} />{l}{k === 'requests' && s && <em>{s.total}</em>}</a>)}</nav>
      <div className="d-user">
        <div><span>{org?.initials || ''}</span><b>{org?.shortName || ''}</b></div>
        <button onClick={out}><Icon n="logout" />Sign Out</button>
      </div>
    </aside>
    {open && <div className="d-scrim" onClick={() => setOpen(false)} />}
    <div className="d-main">
      <header className="d-top">
        {adding && <a className="d-back" href="#/dashboard/resources" aria-label="Back to Resources & Aid"><Icon n="arrow_back" /></a>}
        <button className="d-burger" aria-label={open ? 'Close menu' : 'Open menu'} aria-expanded={open} onClick={() => setOpen(!open)}><Icon n={open ? 'close' : 'menu'} /></button>
        <div><h1>{h}</h1>{sub && <p>{sub}</p>}</div>
        {adding && <span className="d-verified"><Icon n="verified" />APC Verified</span>}
      </header>
      <main className="d-body">
        {error ? <div className="d-card d-msg"><p role="alert">{error}</p><button className="btn primary small" onClick={load}>Try again</button></div>
          : !data ? <div className="d-card d-msg"><p role="status" className="d-spin">Loading…</p></div>
          : section === 'overview' ? <>
            <div className="d-stats four">
              {stat('Requests from APC', s.total, <small className="red">{s.awaiting} awaiting acceptance</small>, 'assignment', 'red')}
              {stat('Accepted Requests', s.accepted, <small className="ok">Approved for APC zones</small>, 'task_alt', 'tl')}
              {stat('Aid Delivered (Units)', s.delivered, <small className="ok">{s.fulfillmentRate}% fulfillment rate</small>, 'local_shipping', 'green')}
              {stat('Available Relief Kits', s.kits, <small className="tl">{s.kitsSummary}</small>, 'inventory_2', 'tl')}
            </div>
            <RequestsTable variant="overview" title="Donation Requests from APC Administrator" text={`Accept or decline specific donation requests sent by ${org.apcName} for zones within its covered surface.`}
              rows={rows.filter(r => r.status !== 'declined').sort((a, b) => b.sentAt.localeCompare(a.sentAt))} onRespond={respond} busyId={busyId} onInspect={() => { window.location.hash = '#/dashboard/requests' }} />
          </>
          : section === 'requests' ? <>
            <div className="d-stats three">
              {stat('Awaiting Acceptance', <span className="red">{s.awaiting}</span>, null, 'pending_actions', 'peach', 'wide')}
              {stat('Accepted by Association', s.accepted, null, 'task_alt', 'green', 'wide')}
              {stat('Declined', s.declined, null, 'cancel', 'grey', 'wide')}
            </div>
            <RequestsTable variant="requests" title="All Requests from APC Administrator" text="Only requests issued by your municipality APC appear here. Record deliveries once aid is dispatched."
              rows={[...rows].sort((a, b) => b.sentAt.localeCompare(a.sentAt))} onRespond={respond} onFulfill={fulfill} busyId={busyId} />
          </>
          : section === 'resources' ? (adding ? <AddResourcePage depots={data.depots} onSave={addResource} /> : <ResourcesPage resources={data.resources} onAdjust={adjust} busyId={busyId} apcName={org.apcName} />)
          : <ProfilePage profile={data.profile} accreditation={data.accreditation} onSave={saveProfile} />}
      </main>
    </div>
  </div>
}
