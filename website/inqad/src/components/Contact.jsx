import { useState } from 'react'
import { Icon } from './ui'
const EMAIL = 'contact@inqad.dz'
const fields = [['name', 'Full Name', 'e.g., Karim Mansouri'], ['email', 'Email', 'name@organization.org'], ['subject', 'Subject', 'Organization registration or platform inquiry'], ['message', 'Message', 'Write your message here...']]
export default function Contact({ notify }) {
  const [v, setV] = useState({ name: '', email: '', subject: '', message: '' })
  const [err, setErr] = useState({})
  const submit = e => {
    e.preventDefault()
    const er = {}
    for (const [k, l] of fields) if (!v[k].trim()) er[k] = `Enter your ${l.toLowerCase()}.`
    if (v.email && !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(v.email)) er.email = 'Enter a valid email address.'
    setErr(er)
    if (Object.keys(er).length) return
    window.location.href = `mailto:${EMAIL}?subject=${encodeURIComponent(v.subject)}&body=${encodeURIComponent(`${v.message}\n\n${v.name} (${v.email})`)}`
    notify('Your email app should open. Send the message from there.')
  }
  return <section id="contact" className="contact"><div className="wrap">
    <div>
      <h2>Contact INQAD</h2>
      <p>Are you a humanitarian organization looking to join INQAD, or a public institution seeking coordination? Reach out to our team.</p>
      <ul>
        <li><Icon n="mail" /><a href={`mailto:${EMAIL}`}>{EMAIL}</a></li>
        <li><Icon n="call" /><a className="mono" href="tel:+21321004580">+213 21 00 45 80</a></li>
        <li><Icon n="location_on" /><span>Algiers, Algeria</span></li>
      </ul>
    </div>
    <form noValidate onSubmit={submit}>
      {fields.map(([k, l, ph]) => {
        const Tag = k === 'message' ? 'textarea' : 'input'
        return <label key={k} className={k}>{l}
          <Tag type={k === 'email' ? 'email' : undefined} rows={k === 'message' ? 4 : undefined} placeholder={ph} value={v[k]} aria-invalid={!!err[k]} onChange={e => setV({ ...v, [k]: e.target.value })} />
          {err[k] && <span role="alert">{err[k]}</span>}</label>
      })}
      <button className="btn primary"><Icon n="send" />Send Message</button>
    </form>
  </div></section>
}
