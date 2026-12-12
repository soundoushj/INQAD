import { stats } from '../config/content'
import { Icon, go } from './ui'
export default function Hero({ notify }) {
  const url = import.meta.env.VITE_APP_DOWNLOAD_URL
  const install = () => url ? window.location.assign(url) : notify('The mobile app download is coming soon.')
  return <section className="wrap hero">
    <div>
      <h1>When Every Second Matters,<br /><em>Help Must Find Its Way.</em></h1>
      <p className="lead">INQAD connects people affected by disasters and emergencies directly with verified humanitarian organizations even when mobile networks fail through a resilient mobile app and a centralized coordination platform.</p>
      <div className="actions">
        <button className="btn primary" onClick={install}><Icon n="download" />Install Our Mobile App</button>
        <button className="btn teal" onClick={() => go('about')}>Explore INQAD<Icon n="arrow_forward" /></button>
      </div>
      <dl className="stats">{stats.map(([t, d]) => <div key={t}><dt>{t}</dt><dd>{d}</dd></div>)}</dl>
    </div>
    {/* PLACEHOLDER: replace this <figure> with your teammate's visual */}
    <figure className="phones">
      <img src="/img/phones.png" alt="INQAD mobile app: SOS and detailed request screens" />
      <img className="badge relay" src="/img/badge-relay.png" alt="Offline Relay Active: 3 nearby devices linked" />
      <img className="badge relief" src="/img/badge-relief.png" alt="Relief Dispatched: matched with local NGO" />
    </figure>
  </section>
}
