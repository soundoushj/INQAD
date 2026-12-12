import { useState } from 'react'
import AuthLayout from '../components/AuthLayout'
import { Field, Status, isEmail } from '../components/FormBits'
import { Icon } from '../components/ui'
import { login } from '../services/authService'

export default function Login({ notify }) {
  const [v, setV] = useState({ email: '', password: '', remember: false })
  const [role, setRole] = useState('association')
  const [err, setErr] = useState({})
  const [status, setStatus] = useState({})
  const [busy, setBusy] = useState(false)
  const signUp = () => { window.location.hash = '#/sign-up' }
  const pick = r => { setRole(r); setErr({}); setStatus({}) }
  const submit = async e => {
    e.preventDefault()
    const er = {}
    if (!isEmail(v.email)) er.email = 'Enter a valid email address.'
    if (!v.password) er.password = 'Enter your password.'
    setErr(er); setStatus({})
    if (Object.keys(er).length) return
    setBusy(true)
    try {
      await login({ ...v, role, email: v.email.trim() })
      window.location.hash = role === 'association' ? '#/dashboard' : '#/admin'
    } catch (x) { setStatus({ type: 'error', text: x.message }) }
    setBusy(false)
  }
  return <AuthLayout
    actions={<><a className="acc-back" href="#/" aria-label="Back to Home"><Icon n="arrow_back" /><span>Back to Home</span></a><button className="btn primary acc-signup" onClick={signUp}>Sign Up</button></>}
    icon={<span className="acc-icon lock"><Icon n="lock_person" /></span>}
    title="Sign in to INQAD" text="Enter your email and password to access your coordination workspace.">
    <div className="lg-tabs" role="group" aria-label="Sign in as">
      {[['association', 'Association', 'volunteer_activism'], ['apc', 'APC Admin', 'account_balance']].map(([k, l, ic]) =>
        <button key={k} type="button" aria-pressed={role === k} onClick={() => pick(k)}><Icon n={ic} />{l}</button>)}
    </div>
    <form noValidate onSubmit={submit}>
      <Field id="email" label="Email" type="email" autoComplete="email" placeholder="name@organization.dz" value={v.email} error={err.email} onChange={e => setV({ ...v, email: e.target.value })} />
      <Field id="password" label="Password" type="password" autoComplete="current-password" placeholder="Enter your password" value={v.password} error={err.password} onChange={e => setV({ ...v, password: e.target.value })} />
      <div className="acc-row">
        <label><input type="checkbox" checked={v.remember} onChange={e => setV({ ...v, remember: e.target.checked })} />Remember Me</label>
        <a href="#/reset-password">Forgot Password?</a>
      </div>
      <Status status={status} />
      <button className="btn primary acc-submit" disabled={busy}>{busy ? 'Signing in…' : <>Log In<Icon n="arrow_forward" /></>}</button>
    </form>
    <hr className="lg-sep" />
    <button type="button" className="lg-alt" onClick={() => pick(role === 'apc' ? 'association' : 'apc')}>
      <Icon n={role === 'apc' ? 'volunteer_activism' : 'account_balance'} />{role === 'apc' ? 'Log in as Association' : 'Log in as APC Administrator'}</button>
    <p className="acc-foot plain">Don't have an account? <button onClick={signUp}>Register your Association.</button></p>
  </AuthLayout>
}
