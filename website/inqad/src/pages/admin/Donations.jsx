import { useEffect, useState } from 'react'
import { Empty, HeaderSlot, Kpis, Loading, Pill, fmtDay } from '../../components/adminBits'
import { getAdminDonations } from '../../services/adminService'

export default function AdminDonations({ slot }) {
  const [d, setD] = useState(null)
  const [error, setError] = useState('')
  const load = () => { setError(''); getAdminDonations().then(setD).catch(e => setError(e.message)) }
  useEffect(load, [])
  if (!d) return <Loading error={error} retry={load} />
  return <>
    <HeaderSlot slot={slot}><span className="a-note">Read-only partner stock · Coordinated by APC</span></HeaderSlot>
    <Kpis stats={d.stats} />
    {!!d.categories.length && <div className="a-cats">{d.categories.map(([n, q]) => <div key={n}><span>{n}</span><b>{q}</b></div>)}</div>}
    <section className="d-card"><div className="d-scroll"><table className="d-table a-table">
      <thead><tr><th>ID</th><th>Item Name</th><th>Category</th><th>Available</th><th>Allocated</th><th>Organization</th><th>Storage</th><th>Expiry</th><th className="end">Status</th></tr></thead>
      <tbody>{d.items.map(i => <tr key={i.id}>
        <td data-l="ID"><span className="mono d-id">{i.id}</span></td><td data-l="Item Name"><b className="a-name">{i.name}</b></td><td data-l="Category">{i.category}</td>
        <td data-l="Available">{i.available}</td><td data-l="Allocated">{i.allocated}</td><td data-l="Organization">{i.organization}</td><td data-l="Storage">{i.storage}</td>
        <td data-l="Expiry" className={i.status === 'expiring' ? 'a-soon' : ''}>{i.expiry ? fmtDay(i.expiry).slice(0, 11) : '—'}</td>
        <td data-l="Status" className="end"><Pill k={i.status} /></td></tr>)}
      {!d.items.length && <Empty cols={9}>No donation stock has been reported by approved organizations yet.</Empty>}</tbody>
    </table></div></section>
  </>
}
