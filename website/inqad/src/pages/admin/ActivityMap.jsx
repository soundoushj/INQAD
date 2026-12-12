import { useEffect, useState } from 'react'
import { Icon } from '../../components/ui'
import { Pill, fmtDate } from '../../components/adminBits'
import MapView, { osmLink } from '../../components/MapView'

const types = { requests: 'Requests', beneficiaries: 'Beneficiaries', sos: 'SOS', calls: 'Calls' }
const legend = ['requests', 'sos', 'calls', 'beneficiaries']
const tone = b => ({ Active: 'new', Logged: 'standard' }[b] || String(b || '').toLowerCase())
const open = p => p.type === 'requests' ? `#/admin/requests/${p.id}` : p.type === 'beneficiaries' ? `#/admin/beneficiaries/${p.id}` : '#/admin/sos'

export default function ActivityMap({ map, apcName }) {
  const [f, setF] = useState('all')
  const [sel, setSel] = useState(map.selected || map.pins[0]?.id || null)
  useEffect(() => setSel(map.selected || map.pins[0]?.id || null), [map])
  const pins = map.pins.filter(p => f === 'all' || p.type === f)
  const cur = pins.find(p => p.id === sel)
  const count = k => map.pins.filter(p => k === 'all' || p.type === k).length
  return <section className="d-card a-pad a-mapcard">
    <h2>Municipal Geographic Activity Map</h2>
    <p className="a-txt">{apcName} · {map.pins.length} geolocated record{map.pins.length === 1 ? '' : 's'} · click a marker for details</p>
    <div className="d-filters a-chips" role="group" aria-label="Map layers">{[['all', 'All'], ...legend.map(k => [k, types[k]])].map(([k, l]) =>
      <button key={k} aria-pressed={f === k} onClick={() => setF(k)}>{l} <span className="a-chipn">{count(k)}</span></button>)}</div>
    <div className="a-map">
      <MapView pins={pins.map(p => ({ ...p, label: `${types[p.type]}: ${p.popup?.ref || p.id}` }))} selected={sel} onSelect={setSel} center={map.center} label="Municipal activity map" />
      <ul className="a-legend" aria-label="Legend">{legend.map(k => <li key={k} className={k}><i />{types[k]}</li>)}</ul>
      {!pins.length && <p className="a-mapempty" role="status">No geolocated {f === 'all' ? 'records' : types[f].toLowerCase()} for this period and area.</p>}
      {cur?.popup && <article className="a-pop">
        <div><span className="mono">{cur.popup.ref}</span><Pill k={tone(cur.popup.badge)}>{cur.popup.badge}</Pill>
          <button className="a-popx" aria-label="Close details" onClick={() => setSel(null)}><Icon n="close" /></button></div>
        <h3>{cur.popup.title}</h3><p>{cur.popup.place}</p><time>{fmtDate(cur.popup.date, true)}</time><footer>{cur.popup.who}</footer>
        <nav className="a-poplinks"><a className="a-link" href={open(cur)}>Open record →</a><a className="a-link mutl" href={osmLink(cur.lat, cur.lng)} target="_blank" rel="noreferrer">Directions ↗</a></nav>
      </article>}
    </div>
  </section>
}
