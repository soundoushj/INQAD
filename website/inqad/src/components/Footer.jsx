import { go } from './ui'
const links = [['Emergency News', 'news'], ['About Us', 'about'], ['Features', 'features'], ['Contact Us', 'contact']]
const stores = [
  ['Google Play', 'play', import.meta.env.VITE_APP_DOWNLOAD_URL, <path d="M2 17a10 10 0 0 1 4.2-8.1L4.4 5.8l1.4-.8 1.9 3.2a10 10 0 0 1 8.6 0L18.2 5l1.4.8-1.8 3.1A10 10 0 0 1 22 17H2Zm5-2.2a1.2 1.2 0 1 0 0-2.4 1.2 1.2 0 0 0 0 2.4Zm10 0a1.2 1.2 0 1 0 0-2.4 1.2 1.2 0 0 0 0 2.4Z" />],
  ['App Store', 'apple', import.meta.env.VITE_APP_STORE_URL, <path d="M7 1h10a2 2 0 0 1 2 2v18a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2V3a2 2 0 0 1 2-2Zm0 4v13h10V5H7Zm3 14.5v1.2h4v-1.2h-4Z" />],
]

export default function Footer({ notify }) {
  return <footer className="site">
    <div className="wrap cols">
      <div>
        <p className="brand">
          <i><img src="/img/logo-white.png" alt="" /></i>
          INQAD · <span lang="ar" dir="rtl">إنقاذ</span>
        </p>
        <p className="about-text">Humanitarian emergency coordination platform connecting affected communities with verified relief organizations, online and offline.</p>
      </div>
      <nav aria-label="Quick links">
        <h3>Quick Links</h3>
        {links.map(([l, id]) => <button key={id} onClick={() => go(id)}>{l}</button>)}
      </nav>
      <div>
        <h3>Mobile App</h3>
        <div className="stores">{stores.map(([name, cls, url, icon]) =>
          <button key={name} className={`btn ${cls}`} onClick={() => url ? window.location.assign(url) : notify(`The ${name} release is coming soon.`)}>
            <svg viewBox="0 0 24 24" aria-hidden="true">{icon}</svg>{name}
          </button>)}</div>
      </div>
    </div>
    <div className="legal"><div className="wrap">
      <span>© 2026 INQAD (<bdi lang="ar">إنقاذ</bdi>). All rights reserved.</span>
      <span>Humanitarian Emergency Coordination Platform</span>
    </div></div>
  </footer>
}
