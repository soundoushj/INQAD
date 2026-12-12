import { useEffect, useRef, useState } from 'react'
import { AuthBar } from '../components/AuthLayout'
import { Field, Select, Status, isEmail } from '../components/FormBits'
import { Icon } from '../components/ui'
import { registerAssociation } from '../services/authService'
import { associationTypes, wilayas, documents, maxFileMB, fileTypes } from '../config/signup'

const steps = [['Association Info', 'Official details', 'Completed'], ['Legal Documents', '5 required files'], ['Account Info', 'Login credentials', 'Credentials set'], ['Review & Submit', 'Final check']]
const emptyInfo = { name: '', regNumber: '', type: '', regDate: '', activity: '', address: '', wilaya: '', commune: '', president: '', legalRep: '', officialEmail: '', phone: '' }
const rules = [
  ['At least 10 characters', p => p.length >= 10],
  ['Includes uppercase, lowercase, and a number', p => /[A-Z]/.test(p) && /[a-z]/.test(p) && /\d/.test(p)],
  ['Includes at least one special symbol', p => /[^A-Za-z0-9\s]/.test(p)],
]
const today = () => new Date().toISOString().slice(0, 10)
const size = b => b < 1048576 ? `${Math.max(1, Math.round(b / 1024))} KB` : `${(b / 1048576).toFixed(1)} MB`
const findWilaya = v => wilayas.find(w => w.toLowerCase() === v.trim().toLowerCase() || w.replace(/ \(\d+\)$/, '').toLowerCase() === v.trim().toLowerCase())

function validateInfo(v) {
  const e = {}, req = (k, m, min = 1) => { if (v[k].trim().length < min) e[k] = m }
  req('name', 'Enter the official association name.', 3)
  if (!/^[A-Za-z0-9][A-Za-z0-9\-/ ]{3,}$/.test(v.regNumber.trim())) e.regNumber = 'Enter a valid registration number.'
  if (!v.type) e.type = 'Select the association type.'
  if (!v.regDate) e.regDate = 'Enter the registration date.'
  else if (v.regDate > today()) e.regDate = 'The date cannot be in the future.'
  req('activity', 'Enter your field of activity.', 3)
  req('address', 'Enter the registered headquarters address.', 5)
  if (!findWilaya(v.wilaya)) e.wilaya = 'Choose a wilaya from the list.'
  req('commune', 'Enter the commune.', 2)
  req('president', 'Enter the president\'s full name.', 3)
  req('legalRep', 'Enter the legal representative\'s full name.', 3)
  if (!isEmail(v.officialEmail)) e.officialEmail = 'Enter a valid email address.'
  const digits = v.phone.replace(/\D/g, '').length
  if (!/^\+?[\d\s().-]+$/.test(v.phone.trim()) || digits < 8 || digits > 15) e.phone = 'Enter a valid phone number.'
  return e
}
const validateDocs = d => Object.fromEntries(documents.filter(x => !d[x.key]).map(x => [x.key, 'This document is required.']))
function validateAccount(a) {
  const e = {}
  if (!isEmail(a.email)) e.email = 'Enter a valid email address.'
  if (!rules.every(([, ok]) => ok(a.password))) e.password = 'Your password does not meet all the requirements.'
  if (a.confirm !== a.password || !a.confirm) e.confirm = 'Passwords do not match.'
  return e
}

export default function SignUp() {
  const [step, setStep] = useState(1)
  const [info, setInfo] = useState(emptyInfo)
  const [docs, setDocs] = useState({})
  const [acct, setAcct] = useState({ email: '', password: '', confirm: '' })
  const [agree, setAgree] = useState(false)
  const [err, setErr] = useState({})
  const [status, setStatus] = useState({})
  const [busy, setBusy] = useState(false)
  const [reference, setReference] = useState(null)
  const title = useRef(null)
  const firstRender = useRef(true)

  useEffect(() => {
    if (firstRender.current) { firstRender.current = false; return }
    window.scrollTo(0, 0); title.current?.focus({ preventScroll: true })
  }, [step])
  const focusErr = useRef(false)
  useEffect(() => {
    if (!focusErr.current) return
    focusErr.current = false
    const el = document.querySelector('.su [aria-invalid=true]')
    if (el) el.focus(); else document.querySelector('.su-doc.bad')?.scrollIntoView({ block: 'center' })
  }, [err])

  const set = k => e => { setInfo({ ...info, [k]: e.target.value }); if (err[k]) setErr({ ...err, [k]: undefined }) }
  const setA = k => e => { setAcct({ ...acct, [k]: e.target.value }); if (err[k]) setErr({ ...err, [k]: undefined }) }
  const pick = (key, file) => {
    if (!file) return
    const bad = !fileTypes.includes(file.type) ? 'Upload a PDF, JPG or PNG file.' : file.size > maxFileMB * 1048576 ? `The file must be ${maxFileMB} MB or smaller.` : ''
    if (bad) return setErr({ ...err, [key]: bad })
    setDocs({ ...docs, [key]: file }); setErr({ ...err, [key]: undefined })
  }
  const check = n => n === 1 ? validateInfo(info) : n === 2 ? validateDocs(docs) : n === 3 ? validateAccount(acct) : {}
  const next = () => {
    const e = check(step); setErr(e)
    if (Object.keys(e).length) { focusErr.current = true; return }
    setStatus({}); setStep(step + 1)
  }
  const goTo = n => { setErr({}); setStatus({}); setStep(n) }
  const submit = async () => {
    if (!agree) return setStatus({ type: 'error', text: 'Please confirm that the information and documents are accurate.' })
    const bad = [1, 2, 3].find(n => Object.keys(check(n)).length)
    if (bad) return goTo(bad)
    setBusy(true); setStatus({})
    try {
      const { reference: ref } = await registerAssociation({
        info: { ...info, name: info.name.trim(), wilaya: findWilaya(info.wilaya), officialEmail: info.officialEmail.trim() },
        account: { accountEmail: acct.email.trim(), password: acct.password }, documents: docs,
      })
      setReference(ref || ''); window.scrollTo(0, 0)
    } catch (x) { setStatus({ type: 'error', text: x.message }) }
    setBusy(false)
  }

  if (reference !== null) return <div className="acc">
    <AuthBar actions={<a className="acc-outline su-login" href="#/">Back to Home</a>} />
    <main><div className="acc-card su-done">
      <span className="su-hour"><Icon n="hourglass_top" /></span>
      <span className="su-pill warn">Pending Verification</span>
      <h1>Your Association Registration Has Been Submitted.</h1>
      <p className="acc-text">The APC administrator will review your official information and legal documents. Once approved, you will be able to log in and access your Organization Dashboard.</p>
      <dl className="su-ref">
        {reference && <div><dt>Application Reference</dt><dd className="mono">{reference}</dd></div>}
        <div><dt>Current Status</dt><dd className="warn">Pending APC Approval</dd></div>
      </dl>
      <div className="su-done-btns"><a className="acc-outline su-login" href="#/">Return to Home</a><a className="btn primary" href="#/login">Go to Login</a></div>
    </div></main>
  </div>

  const state = n => n === step ? 'on' : n < step ? 'done' : ''
  const sub = n => n < step ? (n === 2 ? `${documents.length} / ${documents.length} Uploaded` : steps[n - 1][2]) : steps[n - 1][1]
  const f = (id, label, extra) => <Field id={id} label={label} value={info[id]} error={err[id]} onChange={set(id)} {...extra} />
  const actions = (nextLabel, onNext, back = step - 1) => <div className="su-actions">
    {step > 1 && <button type="button" className="su-back" onClick={() => goTo(back)}><Icon n="arrow_back" />Back</button>}
    <button type="button" className="btn primary" disabled={busy} onClick={onNext}>{busy ? 'Submitting…' : <>{nextLabel}<Icon n={step === 4 ? 'check_circle' : 'arrow_forward'} /></>}</button>
  </div>
  const head = (t, s) => <><h2 ref={title} tabIndex={-1}>{t}</h2><p className="su-sub">{s}</p></>

  return <div className="acc su">
    <AuthBar actions={<><span className="su-hint">Already registered?</span><a className="acc-outline su-login" href="#/login">Log In</a></>} />
    <main className="su-main">
      <div className="su-head">
        <div><p className="su-eyebrow">Association Onboarding</p><h1>Register Your Humanitarian Association</h1></div>
        <span className="su-pill">Step {step} of 4</span>
      </div>
      <ol className="su-steps" aria-label="Registration progress">
        {steps.map(([t], i) => { const n = i + 1; return <li key={t}>
          <button type="button" className={`su-step ${state(n)}`} aria-current={n === step ? 'step' : undefined} disabled={n >= step} onClick={() => goTo(n)}>
            <b>{n < step ? <Icon n="check" /> : n}</b><span><strong>{t}</strong><em>{sub(n)}</em></span>
          </button></li> })}
      </ol>

      <section className="su-card" aria-live="polite">
        {step === 1 && <form noValidate onSubmit={e => { e.preventDefault(); next() }}>
          {head('1. Official Association Information', 'Provide your legally registered association details for APC verification.')}
          <div className="su-grid">
            {f('name', 'Official Association Name', { wrap: 'full', autoComplete: 'organization' })}
            {f('regNumber', 'Registration Number', { className: 'mono' })}
            <Select id="type" label="Association Type" placeholder="Select type" options={associationTypes} value={info.type} error={err.type} onChange={set('type')} />
            {f('regDate', 'Registration Date', { type: 'date', max: today() })}
            {f('activity', 'Field of Activity')}
            {f('address', 'Registered Headquarters Address', { wrap: 'full', autoComplete: 'street-address' })}
            {f('wilaya', 'Wilaya', { list: 'wilayas', autoComplete: 'off' })}
            {f('commune', 'Commune')}
            {f('president', 'Association President Full Name')}
            {f('legalRep', 'Legal Representative Full Name')}
            {f('officialEmail', 'Official Email', { type: 'email', autoComplete: 'email' })}
            {f('phone', 'Official Phone Number', { type: 'tel', autoComplete: 'tel', className: 'mono' })}
          </div>
          <datalist id="wilayas">{wilayas.map(w => <option key={w} value={w} />)}</datalist>
          <div className="su-actions"><button className="btn primary">Continue to Legal Documents<Icon n="arrow_forward" /></button></div>
        </form>}

        {step === 2 && <div>
          {head('2. Required Legal Documents', 'Upload PDF or scanned copies of all five official documents for APC review.')}
          <ul className="su-docs">{documents.map(d => { const file = docs[d.key]; return <li key={d.key} className={`su-doc${err[d.key] ? ' bad' : ''}`}>
            <i className={file ? '' : 'idle'}><Icon n={d.icon} /></i>
            <div className="su-doc-t"><h3>{d.title}</h3><p className="mono">{file ? `${file.name} · ${size(file.size)}` : `PDF, JPG or PNG · max ${maxFileMB} MB`}</p></div>
            <div className="su-doc-a">
              <span className={`su-pill ${file ? 'ok' : 'idle'}`}>{file ? 'Uploaded' : 'Required'}</span>
              <label className="su-small"><input className="sr" type="file" accept=".pdf,.jpg,.jpeg,.png,application/pdf,image/jpeg,image/png" onChange={e => { pick(d.key, e.target.files[0]); e.target.value = '' }} />{file ? 'Replace' : 'Upload'}</label>
            </div>
            {err[d.key] && <p className="su-doc-e" role="alert">{err[d.key]}</p>}
          </li> })}</ul>
          {actions('Continue to Account Info', next)}
        </div>}

        {step === 3 && <form noValidate onSubmit={e => { e.preventDefault(); next() }}>
          {head('3. Account Credentials', 'Create your association login email and password. Access will be unlocked after APC approval.')}
          <div className="su-acct">
            <Field id="email" label="Account Email" type="email" autoComplete="email" value={acct.email} error={err.email} onChange={setA('email')} />
            <Field id="password" label="Password" type="password" autoComplete="new-password" value={acct.password} error={err.password} onChange={setA('password')} />
            <Field id="confirm" label="Confirm Password" type="password" autoComplete="new-password" value={acct.confirm} error={err.confirm} onChange={setA('confirm')} />
            <div className="su-rules"><h3>Password Requirements</h3><ul>{rules.map(([t, ok]) => <li key={t} className={ok(acct.password) ? 'ok' : ''}><Icon n={ok(acct.password) ? 'check_circle' : 'radio_button_unchecked'} />{t}</li>)}</ul></div>
          </div>
          <div className="su-actions">
            <button type="button" className="su-back" onClick={() => goTo(2)}><Icon n="arrow_back" />Back</button>
            <button className="btn primary">Review &amp; Submit<Icon n="arrow_forward" /></button>
          </div>
        </form>}

        {step === 4 && <div>
          {head('4. Review and Submit', 'Verify all association details and documents before submitting to the APC administrator.')}
          <div className="su-rev">
            <div className="su-box"><header><h3>Association Information</h3><button type="button" onClick={() => goTo(1)}>Edit</button></header>
              <div className="su-kv">
                <p><span>Name: </span>{info.name}</p><p><span>Reg. Number: </span><b className="mono">{info.regNumber}</b></p>
                <p><span>Type: </span>{info.type} · {findWilaya(info.wilaya)}</p><p><span>President: </span>{info.president}</p>
                <p><span>Official Email: </span>{info.officialEmail}</p><p><span>Phone: </span><b className="mono">{info.phone}</b></p>
              </div></div>
            <div className="su-box"><header><h3>Legal Documents ({Object.keys(docs).length} / {documents.length} Uploaded)</h3><button type="button" onClick={() => goTo(2)}>Edit</button></header>
              <div className="su-chips">{documents.map(d => <span key={d.key}>{d.short}</span>)}</div></div>
            <div className="su-box"><header><h3>Account Credentials</h3><button type="button" onClick={() => goTo(3)}>Edit</button></header>
              <p className="su-kv1"><span>Login Email: </span>{acct.email}</p></div>
          </div>
          <label className="su-confirm"><input type="checkbox" checked={agree} onChange={e => { setAgree(e.target.checked); setStatus({}) }} />I confirm that all association details and uploaded legal documents are accurate and authentic.</label>
          <Status status={status} />
          {actions('Submit Registration', submit)}
        </div>}
      </section>
    </main>
  </div>
}
