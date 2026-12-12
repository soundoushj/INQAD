import { useEffect, useState } from 'react'
import { Area, Field, Select, isEmail } from '../../components/FormBits'
import { Icon } from '../../components/ui'
import { Empty, HeaderSlot, Loading, fmtDate } from '../../components/adminBits'
import { getAdminSettings, saveAdminSettings, addStaff, publishNews } from '../../services/adminService'

const langs = [['ar', 'العربية'], ['fr', 'Français'], ['en', 'English']]
const staffRoles = ['Municipality Admin', 'Request Manager', 'Org Coordinator']
const newsCategories = ['Earthquake', 'Floods', 'Wildfires', 'Other']
const strong = p => p.length >= 10 && /[A-Z]/.test(p) && /[a-z]/.test(p) && /\d/.test(p) && /[^A-Za-z0-9\s]/.test(p)
const emptyStaff = { full_name: '', email: '', role: staffRoles[1], password: '' }
const emptyNews = { title: '', category: newsCategories[0], description: '', source: '', url: '', image: '' }
const focusBad = sel => setTimeout(() => document.querySelector(`${sel} [aria-invalid=true]`)?.focus(), 0)

function StaffForm({ notify, onDone, onCancel }) {
  const [v, setV] = useState(emptyStaff), [err, setErr] = useState({}), [busy, setBusy] = useState(false)
  const set = k => e => { setV({ ...v, [k]: e.target.value }); setErr({ ...err, [k]: undefined }) }
  const submit = async e => {
    e.preventDefault()
    const er = {}
    if (v.full_name.trim().length < 3) er.full_name = 'Enter the full name.'
    if (!isEmail(v.email)) er.email = 'Enter a valid email address.'
    if (!strong(v.password)) er.password = 'At least 10 characters with upper, lower case, a number and a symbol.'
    setErr(er)
    if (Object.keys(er).length) return focusBad('#a-staff')
    setBusy(true)
    try { await addStaff({ ...v, full_name: v.full_name.trim(), email: v.email.trim() }); notify(`${v.full_name.trim()} can now sign in as APC Admin.`); onDone() } catch (x) { notify(x.message) }
    setBusy(false)
  }
  return <form id="a-staff" className="a-subform" noValidate onSubmit={submit}>
    <Field id="s-name" label="Full Name" value={v.full_name} error={err.full_name} onChange={set('full_name')} />
    <Field id="s-email" label="Email" type="email" autoComplete="off" value={v.email} error={err.email} onChange={set('email')} />
    <Select id="s-role" label="Role" options={staffRoles} value={v.role} onChange={set('role')} />
    <Field id="s-pass" label="Temporary Password" type="password" autoComplete="new-password" value={v.password} error={err.password} onChange={set('password')} />
    <div className="a-btns end"><button type="button" className="a-upd" onClick={onCancel}>Cancel</button><button className="a-redbtn sm" disabled={busy}>{busy ? 'Adding…' : 'Add Administrator'}</button></div>
  </form>
}

function NewsForm({ notify }) {
  const [v, setV] = useState(emptyNews), [err, setErr] = useState({}), [busy, setBusy] = useState(false)
  const set = k => e => { setV({ ...v, [k]: e.target.value }); setErr({ ...err, [k]: undefined }) }
  const submit = async e => {
    e.preventDefault()
    const er = {}
    if (v.title.trim().length < 3) er.title = 'Enter a headline (3 characters or more).'
    if (v.url.trim() && !/^https?:\/\//.test(v.url.trim())) er.url = 'Use a full link starting with https://'
    if (v.image.trim() && !/^https?:\/\//.test(v.image.trim())) er.image = 'Use a full image link starting with https://'
    setErr(er)
    if (Object.keys(er).length) return focusBad('#a-news')
    setBusy(true)
    const body = Object.fromEntries(Object.entries(v).map(([k, x]) => [k, x.trim()]).filter(([k, x]) => x || k === 'description'))
    try { await publishNews(body); notify('Update published on the INQAD website.'); setV(emptyNews) } catch (x) { notify(x.message) }
    setBusy(false)
  }
  return <form id="a-news" className="d-card a-pad" noValidate onSubmit={submit}>
    <h2 className="a-h2">Publish Emergency Update</h2><p className="a-txt">Shown in “Latest Emergency Updates” on the public website.</p>
    <div className="su-grid a-gap">
      <Field id="n-title" wrap="full" label="Headline" value={v.title} error={err.title} onChange={set('title')} />
      <Select id="n-cat" label="Category" options={newsCategories} value={v.category} onChange={set('category')} />
      <Field id="n-source" label="Source (optional)" placeholder="e.g. APC Béjaïa · Civil Protection" value={v.source} onChange={set('source')} />
      <Area id="n-desc" wrap="full" label="Summary" rows={3} value={v.description} onChange={set('description')} />
      <Field id="n-url" label="Article link (optional)" type="url" placeholder="https://" value={v.url} error={err.url} onChange={set('url')} />
      <Field id="n-img" label="Image link (optional)" type="url" placeholder="https://" value={v.image} error={err.image} onChange={set('image')} />
    </div>
    <div className="a-btns end"><button className="a-redbtn sm" disabled={busy}><Icon n="campaign" />{busy ? 'Publishing…' : 'Publish Update'}</button></div>
  </form>
}

export default function AdminSettings({ notify, slot }) {
  const [d, setD] = useState(null)
  const [error, setError] = useState('')
  const [v, setV] = useState(null), [err, setErr] = useState({}), [busy, setBusy] = useState(false), [adding, setAdding] = useState(false)
  const load = () => { setError(''); return getAdminSettings().then(x => { setD(x); setV(cur => cur || { name: x.municipality.name, address: x.municipality.address, language: x.language }) }).catch(e => setError(e.message)) }
  useEffect(() => { load() }, [])
  if (!d || !v) return <Loading error={error} retry={load} />
  const set = k => e => { setV({ ...v, [k]: e.target.value }); setErr({ ...err, [k]: undefined }) }
  const submit = async e => {
    e.preventDefault()
    const er = {}
    if (v.name.trim().length < 3) er.name = 'Enter the municipality name.'
    if (v.address.trim().length < 5) er.address = 'Enter the official address.'
    setErr(er)
    if (Object.keys(er).length) return focusBad('#a-settings')
    setBusy(true)
    try { await saveAdminSettings({ name: v.name.trim(), address: v.address.trim(), language: v.language }); notify('Settings saved.'); load() } catch (x) { notify(x.message) }
    setBusy(false)
  }
  return <>
    <HeaderSlot slot={slot}><button className="a-redbtn" form="a-settings" disabled={busy}>{busy ? 'Saving…' : 'Save Changes'}</button></HeaderSlot>
    <div className="a-eq top">
      <form id="a-settings" className="d-card a-pad" noValidate onSubmit={submit}>
        <h2 className="a-h2">Municipality Profile</h2>
        <Field id="mname" label="Municipality Name" value={v.name} error={err.name} onChange={set('name')} />
        <Field id="maddr" label="Official Address" value={v.address} error={err.address} onChange={set('address')} />
        <hr className="a-hr" /><h3 className="a-h3">Interface Language</h3>
        <div className="a-langs" role="group" aria-label="Interface language">{langs.map(([k, l]) => <button type="button" key={k} lang={k} aria-pressed={v.language === k} onClick={() => setV({ ...v, language: k })}>{l}</button>)}</div>
      </form>
      <section className="d-card a-pad"><div className="a-head"><h2 className="a-h2">Administrator Accounts &amp; Roles</h2>
        {!adding && <button className="a-upd sm" onClick={() => setAdding(true)}>+ Add Staff</button>}</div>
        {adding && <StaffForm notify={notify} onCancel={() => setAdding(false)} onDone={() => { setAdding(false); load() }} />}
        <ul className="a-staff">{d.staff.map(s => <li key={s.email}><div><b>{s.name}</b><span>{s.email}</span></div><span className={`a-pill ${s.admin ? 'new' : 'standard'}`}>{s.role}</span></li>)}</ul></section>
    </div>
    <NewsForm notify={notify} />
    <section className="d-card a-pad"><h2 className="a-h2">Recent Administrative Activity Logs</h2>
      <div className="d-scroll"><table className="d-table a-table slim"><thead><tr><th>Administrator</th><th>Action Performed</th><th>Related Record</th><th className="end">Date &amp; Time</th></tr></thead>
        <tbody>{d.logs.map((l, i) => <tr key={l.record + l.date + i}><td data-l="Administrator">{l.admin}</td><td data-l="Action Performed">{l.action}</td><td data-l="Related Record"><span className="mono">{l.record}</span></td><td data-l="Date & Time" className="end">{fmtDate(l.date, true)}</td></tr>)}
          {!d.logs.length && <Empty cols={4}>No administrative activity recorded yet.</Empty>}</tbody></table></div></section>
  </>
}
