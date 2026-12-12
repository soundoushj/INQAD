import { useState } from 'react'
import { Field, Status, isEmail } from '../components/FormBits'
import { Icon } from '../components/ui'

export default function ProfilePage({ profile, accreditation, onSave }) {
  const [v, setV] = useState({ name: profile.name, president: profile.president, phone: profile.phone, email: profile.email, address: profile.address })
  const [err, setErr] = useState({})
  const [status, setStatus] = useState({})
  const [busy, setBusy] = useState(false)
  const set = k => e => { setV({ ...v, [k]: e.target.value }); if (err[k]) setErr({ ...err, [k]: undefined }) }
  const verified = accreditation.filter(a => a.status === 'verified').length
  const submit = async e => {
    e.preventDefault()
    const er = {}, digits = v.phone.replace(/\D/g, '').length
    if (v.name.trim().length < 3) er.name = 'Enter the official association name.'
    if (v.president.trim().length < 3) er.president = 'Enter the full name.'
    if (!/^\+?[\d\s().-]+$/.test(v.phone.trim()) || digits < 8 || digits > 15) er.phone = 'Enter a valid phone number.'
    if (!isEmail(v.email)) er.email = 'Enter a valid email address.'
    if (v.address.trim().length < 5) er.address = 'Enter the headquarters address.'
    setErr(er); setStatus({})
    if (Object.keys(er).length) return setTimeout(() => document.querySelector('.d-prof [aria-invalid=true]')?.focus(), 0)
    setBusy(true)
    try { await onSave({ name: v.name.trim(), president: v.president.trim(), phone: v.phone.trim(), email: v.email.trim(), address: v.address.trim() }) }
    catch (x) { setStatus({ type: 'error', text: x.message }) }
    setBusy(false)
  }
  return <div className="d-prof">
    <form className="d-card" noValidate onSubmit={submit}>
      <div className="d-id-head">
        <span>{profile.initials}</span>
        <div><h2>{profile.name}</h2><p className="mono">Reg: {profile.regNumber} · {profile.wilaya}</p></div>
        {profile.status === 'approved' && <span className="d-badge accepted">Approved</span>}
      </div>
      <div className="su-grid two">
        <Field id="name" wrap="full" label="Official Association Name" value={v.name} error={err.name} onChange={set('name')} />
        <Field id="president" label="President / Legal Representative" value={v.president} error={err.president} onChange={set('president')} />
        <Field id="authority" label="Wilaya & APC Authority" value={`${profile.wilaya} · ${profile.authority}`} disabled readOnly />
        <Field id="phone" label="Official Phone" type="tel" value={v.phone} error={err.phone} onChange={set('phone')} />
        <Field id="email" label="Official Email" type="email" value={v.email} error={err.email} onChange={set('email')} />
        <Field id="address" wrap="full" label="Headquarters Address" value={v.address} error={err.address} onChange={set('address')} />
      </div>
      <Status status={status} />
      <div className="su-actions flat"><button className="btn primary" disabled={busy}>{busy ? 'Saving…' : <><Icon n="save" />Save Changes</>}</button></div>
    </form>
    <section className="d-card d-acc">
      <div className="d-acc-head"><h2>Legal Accreditation</h2><span className="d-badge sm in">{verified} / {accreditation.length} Verified</span></div>
      <p>Documents verified by APC Administrator during onboarding.</p>
      <ul>{accreditation.map(a => <li key={a.label}><Icon n="check_circle" /><b>{a.label}</b><span className={a.status === 'verified' ? 'ok' : ''}>{a.status === 'verified' ? 'Verified' : 'Pending'}</span></li>)}</ul>
    </section>
  </div>
}
