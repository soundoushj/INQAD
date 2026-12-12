import { useState } from 'react'
import AuthLayout from '../components/AuthLayout'
import { Field, Status, isEmail } from '../components/FormBits'
import { Icon } from '../components/ui'
import { requestPasswordReset, confirmPasswordReset } from '../services/authService'

const rules = [
  ['At least 10 characters', p => p.length >= 10],
  ['Includes uppercase, lowercase, and a number', p => /[A-Z]/.test(p) && /[a-z]/.test(p) && /\d/.test(p)],
  ['Includes at least one special symbol', p => /[^A-Za-z0-9\s]/.test(p)],
]
const back = cls => <a className={cls} href="#/login"><Icon n="arrow_back" />Return to Login</a>

// Step 2: the emailed link (#/reset-password?token=…) sets the new password.
function NewPassword({ token }) {
  const [v, setV] = useState({ password: '', confirm: '' })
  const [err, setErr] = useState({})
  const [status, setStatus] = useState({})
  const [busy, setBusy] = useState(false)
  const [done, setDone] = useState(false)
  const submit = async e => {
    e.preventDefault()
    const er = {}
    if (!rules.every(([, ok]) => ok(v.password))) er.password = 'Your password does not meet all the requirements.'
    if (!v.confirm || v.confirm !== v.password) er.confirm = 'Passwords do not match.'
    setErr(er); setStatus({})
    if (Object.keys(er).length) return
    setBusy(true)
    try { await confirmPasswordReset(token, v.password); setDone(true) } catch (x) { setStatus({ type: 'error', text: x.message }) }
    setBusy(false)
  }
  if (done) return <AuthLayout actions={back('acc-outline')} icon={<span className="acc-icon key"><Icon n="task_alt" /></span>}
    title="Password updated" text="Your password has been changed and all previous sessions were signed out.">
    <a className="btn primary acc-submit" href="#/login">Go to Login<Icon n="arrow_forward" /></a>
  </AuthLayout>
  return <AuthLayout actions={back('acc-outline')} icon={<span className="acc-icon key"><Icon n="vpn_key" /></span>}
    title="Choose a new password" text="Enter a new password for your INQAD account.">
    <form noValidate onSubmit={submit}>
      <Field id="password" label="New Password" type="password" autoComplete="new-password" value={v.password} error={err.password} onChange={e => setV({ ...v, password: e.target.value })} />
      <Field id="confirm" label="Confirm Password" type="password" autoComplete="new-password" value={v.confirm} error={err.confirm} onChange={e => setV({ ...v, confirm: e.target.value })} />
      <ul className="acc-rules">{rules.map(([t, ok]) => <li key={t} className={ok(v.password) ? 'ok' : ''}><Icon n={ok(v.password) ? 'check_circle' : 'radio_button_unchecked'} />{t}</li>)}</ul>
      <Status status={status} />
      <button className="btn primary acc-submit" disabled={busy}>{busy ? 'Saving…' : <>Update Password<Icon n="check" /></>}</button>
    </form>
    <div className="acc-foot">{back('acc-return')}</div>
  </AuthLayout>
}

export default function ResetPassword({ route = '' }) {
  const token = new URLSearchParams(route.split('?')[1] || '').get('token')
  const [email, setEmail] = useState('')
  const [error, setError] = useState('')
  const [status, setStatus] = useState({})
  const [busy, setBusy] = useState(false)
  if (token) return <NewPassword token={token} />
  const submit = async e => {
    e.preventDefault()
    setStatus({})
    if (!isEmail(email)) return setError('Enter a valid email address.')
    setError(''); setBusy(true)
    try {
      await requestPasswordReset(email.trim())
      setStatus({ type: 'ok', text: 'If an account exists for this email, a reset link is on its way.' })
    } catch (x) { setStatus({ type: 'error', text: x.message }) }
    setBusy(false)
  }
  return <AuthLayout actions={back('acc-outline')} icon={<span className="acc-icon key"><Icon n="vpn_key" /></span>}
    title="Reset your password" text="Enter the email address associated with your INQAD account and we will send you a password reset link.">
    <form noValidate onSubmit={submit}>
      <Field id="email" label="Email" type="email" autoComplete="email" placeholder="name@organization.dz" value={email} error={error} onChange={e => setEmail(e.target.value)} />
      <Status status={status} />
      <button className="btn primary acc-submit" disabled={busy}>{busy ? 'Sending…' : <>Send Reset Link<Icon n="send" /></>}</button>
    </form>
    <div className="acc-foot">{back('acc-return')}</div>
  </AuthLayout>
}
