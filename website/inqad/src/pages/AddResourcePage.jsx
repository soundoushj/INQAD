import { useState } from 'react'
import { Area, Field, Select, Status } from '../components/FormBits'
import { Icon } from '../components/ui'
import { categories, availability, unitTypes } from '../config/dashboardOptions'

const today = () => new Date().toISOString().slice(0, 10)

export default function AddResourcePage({ depots, onSave }) {
  const [v, setV] = useState({ name: '', category: categories[0], status: 'in', quantity: '', unit: unitTypes[0], depot: depots[0] || '', expiry: '', notes: '' })
  const [err, setErr] = useState({})
  const [status, setStatus] = useState({})
  const [busy, setBusy] = useState(false)
  const set = k => e => { setV({ ...v, [k]: e.target.value }); if (err[k]) setErr({ ...err, [k]: undefined }) }
  const submit = async e => {
    e.preventDefault()
    const er = {}
    if (v.name.trim().length < 3) er.name = 'Enter the resource name.'
    if (!/^\d+$/.test(v.quantity.trim()) || +v.quantity < 1) er.quantity = 'Enter a whole number of 1 or more.'
    if (v.depot.trim().length < 2) er.depot = 'Enter or select a storage depot.'
    if (v.expiry && v.expiry < today()) er.expiry = 'The expiry date cannot be in the past.'
    setErr(er); setStatus({})
    if (Object.keys(er).length) return setTimeout(() => document.querySelector('.d-form [aria-invalid=true]')?.focus(), 0)
    setBusy(true)
    try { await onSave({ ...v, name: v.name.trim(), depot: v.depot.trim(), quantity: +v.quantity, expiry: v.expiry || null, notes: v.notes.trim() || null }) }
    catch (x) { setStatus({ type: 'error', text: x.message }); setBusy(false) }
  }
  return <form className="d-card d-form" noValidate onSubmit={submit}>
    <h2>Resource Details</h2><p className="sub">Enter the item name, category, quantity, and storage depot.</p>
    <div className="su-grid">
      <Field id="name" wrap="full" label="Resource / Item Name" placeholder="e.g. Winter Wool Blankets & Sleeping Mats" value={v.name} error={err.name} onChange={set('name')} />
      <Select id="category" label="Category" options={categories} value={v.category} onChange={set('category')} />
      <div className="acc-field"><label htmlFor="status">Availability Status</label><div className="sel">
        <select id="status" name="status" value={v.status} onChange={set('status')}>{availability.map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select><Icon n="expand_more" /></div></div>
      <Field id="quantity" label="Quantity" type="number" inputMode="numeric" min="1" step="1" placeholder="e.g. 120" value={v.quantity} error={err.quantity} onChange={set('quantity')} />
      <Select id="unit" label="Unit Type" options={unitTypes} value={v.unit} onChange={set('unit')} />
      <Field id="depot" label="Storage Warehouse / Depot" list="depots" autoComplete="off" placeholder="e.g. Warehouse A · Bab El Oued" value={v.depot} error={err.depot} onChange={set('depot')} />
      <datalist id="depots">{depots.map(d => <option key={d} value={d} />)}</datalist>
      <Field id="expiry" label="Expiry Date (Optional)" type="date" min={today()} value={v.expiry} error={err.expiry} onChange={set('expiry')} />
      <Area id="notes" wrap="full" label="Notes for APC Coordinator" rows={3} placeholder="Packaging details, cold-chain requirements, or pickup hours..." value={v.notes} onChange={set('notes')} />
    </div>
    <Status status={status} />
    <div className="su-actions">
      <a className="su-back" href="#/dashboard/resources">Cancel</a>
      <button className="btn primary" disabled={busy}>{busy ? 'Saving…' : <><Icon n="add_circle" />Save &amp; Sync Resource</>}</button>
    </div>
  </form>
}
