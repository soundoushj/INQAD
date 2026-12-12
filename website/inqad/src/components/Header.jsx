import { useState } from 'react'
import { nav } from '../config/content'
import { Icon, go } from './ui'
export default function Header({ notify }) {
  const [open, setOpen] = useState(false)
  return <header className="wrap nav">
    <button className="logo" onClick={() => go('top')}>
  <img src="/img/logo.png" alt="" />
</button>
    <button className="burger" aria-label="Menu" aria-expanded={open} onClick={() => setOpen(!open)}><Icon n={open ? 'close' : 'menu'} /></button>
    <nav className={open ? 'open' : ''}>
      <div className="links">{nav.map(([l, id]) => <button key={id} onClick={() => { go(id); setOpen(false) }}>{l}</button>)}</div>
      <div className="auth">
      <button className="login" onClick={() => { window.location.hash = '#/login' }}>Log In</button>
      <button className="btn primary small" onClick={() => { window.location.hash = '#/sign-up' }}>Sign Up</button>
      </div>
    </nav>
  </header>
}
