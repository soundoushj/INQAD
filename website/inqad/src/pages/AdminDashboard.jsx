import { useCallback, useEffect, useState } from 'react'
import { Icon } from '../components/ui'
import { SearchBox } from '../components/adminBits'
import AdminOverview from './admin/Overview'
import AdminRequests from './admin/Requests'
import AdminBeneficiaries from './admin/Beneficiaries'
import AdminOrganizations from './admin/Organizations'
import AdminDonations from './admin/Donations'
import AdminSos from './admin/Sos'
import AdminStatistics from './admin/Statistics'
import AdminSettings from './admin/Settings'
import { getAdminOverview, signOut } from '../services/adminService'

// [key, label, icon, page title]. The "sos" icon is rendered as the red SOS mark.
const nav = [['overview', 'Dashboard', 'dashboard', 'Municipal Operations Overview'], ['requests', 'Assistance Requests', 'assignment', 'Assistance Requests Coordination'], ['beneficiaries', 'Beneficiaries', 'groups', 'Registered Beneficiaries'],
  ['organizations', 'Organizations', 'apartment', 'Local Humanitarian Organizations'], ['donations', 'Donations', 'inventory_2', 'Donation Availability Overview'], ['sos', 'SOS & Emergency Calls', 'sos', 'SOS Alerts & Emergency Calls'],
  ['statistics', 'Statistics & Reports', 'bar_chart', 'Humanitarian Statistics & Reports'], ['settings', 'Settings', 'settings', 'Municipal Workspace Settings']]
const href = k => k === 'overview' ? '#/admin' : `#/admin/${k}`

export default function AdminDashboard({ route, notify }) {
  const section = nav.find(n => n[0] === route.split('/')[2])?.[0] || 'overview'
  const recordId = decodeURIComponent(route.split('/')[3] || '')
  const title = nav.find(n => n[0] === section)[3]
  const [data, setData] = useState(null)
  const [error, setError] = useState('')
  const [open, setOpen] = useState(false)
  const [period, setPeriod] = useState('')
  const [area, setArea] = useState('')
  const [q, setQ] = useState('')
  const [slot, setSlot] = useState(null)
  const load = useCallback(() => { setError(''); getAdminOverview({ period, area }).then(setData).catch(e => setError(e.message)) }, [period, area])
  useEffect(load, [load])
  useEffect(() => setOpen(false), [section])
  const out = async () => { await signOut(); window.location.hash = '#/login' }
  const admin = data?.admin
  const search = () => { window.location.hash = '#/admin/requests' }

  return <div className="d">
    <aside className={`d-side${open ? ' open' : ''}`}>
      <a className="d-brand" href="#/"><img src="/img/logo.png" alt="" /><span><b>INQAD <i lang="ar">إنقاذ</i></b></span></a>
      <nav aria-label="Admin dashboard">{nav.map(([k, l, ic]) => <a key={k} href={href(k)} aria-current={k === section ? 'page' : undefined}>
        {ic === 'sos' ? <span className="a-sosmark" aria-hidden="true">SOS</span> : <Icon n={ic} />}{l}{k === 'requests' && data?.badges?.requests != null && <em>{data.badges.requests}</em>}</a>)}</nav>
      <div className="d-user">
        <div><span>{admin?.initials || ''}</span><b>{admin?.name || ''}</b></div>
        <button onClick={out}><Icon n="logout" />Sign Out</button>
      </div>
    </aside>
    {open && <div className="d-scrim" onClick={() => setOpen(false)} />}
    <div className="d-main">
      <header className="d-top a-top">
        <button className="d-burger" aria-label={open ? 'Close menu' : 'Open menu'} aria-expanded={open} onClick={() => setOpen(!open)}><Icon n={open ? 'close' : 'menu'} /></button>
        <div className="a-title"><h1>{title}</h1></div>
        <div className="a-actions" ref={setSlot} />
        {section === 'overview' && <>
          <SearchBox value={q} onChange={setQ} onSubmit={search} placeholder="Search request ID, beneficiary, organization…" />
          <button className="a-bell" title="Active SOS alerts" aria-label={`Active SOS alerts${data?.badges?.notifications ? `: ${data.badges.notifications}` : ''}`} onClick={() => { window.location.hash = '#/admin/sos' }}>
            <Icon n="notifications" />{!!data?.badges?.notifications && <em>{data.badges.notifications}</em>}</button></>}
      </header>
      <main className="d-body">
        {section === 'overview' ? <AdminOverview data={data} error={error} retry={load} period={period || data?.periods?.[0] || ''} area={area || data?.areas?.[0] || ''}
            onPeriod={v => setPeriod(v)} onArea={v => setArea(v === data?.areas?.[0] ? '' : v)} />
          : section === 'requests' ? <AdminRequests key={recordId} notify={notify} initialQuery={q} initialId={recordId} onChange={load} />
          : section === 'beneficiaries' ? <AdminBeneficiaries key={recordId} notify={notify} initialId={recordId} />
          : section === 'organizations' ? <AdminOrganizations notify={notify} slot={slot} onChange={load} />
          : section === 'donations' ? <AdminDonations slot={slot} />
          : section === 'sos' ? <AdminSos notify={notify} onChange={load} />
          : section === 'statistics' ? <AdminStatistics notify={notify} slot={slot} />
          : <AdminSettings notify={notify} slot={slot} />}
      </main>
    </div>
  </div>
}
