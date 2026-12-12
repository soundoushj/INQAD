import { useEffect, useRef } from 'react'
import L from 'leaflet'
import 'leaflet/dist/leaflet.css'
import { Icon } from './ui'

// Interactive OpenStreetMap (Leaflet): drag to pan, +/- or wheel (after clicking the map) to zoom, markers are keyboard focusable.
// pins: [{ id, type: 'requests'|'beneficiaries'|'sos'|'calls', lat, lng, label? }]
const glyph = { requests: 'assignment', beneficiaries: 'groups', calls: 'call' }
const ALGIERS = { lat: 36.7538, lng: 3.0588 }
const icon = (type, on) => L.divIcon({
  className: 'lf-pin', iconSize: [44, 44], iconAnchor: [22, 22],
  html: `<span class="a-pin ${type}${on ? ' on' : ''}">${type === 'sos' ? '<b>SOS</b>' : `<span class="ms">${glyph[type] || 'location_on'}</span>`}</span>`,
})
const valid = p => Number.isFinite(p.lat) && Number.isFinite(p.lng)

export const osmLink = (lat, lng) => `https://www.openstreetmap.org/?mlat=${lat}&mlon=${lng}#map=17/${lat}/${lng}`

export default function MapView({ pins, selected, onSelect, center, className = '', label = 'Map', single = 15 }) {
  const el = useRef(null), map = useRef(null), layer = useRef(null), pick = useRef(onSelect)
  pick.current = onSelect
  const shown = pins.filter(valid)
  const key = shown.map(p => `${p.id}:${p.type}:${p.lat}:${p.lng}`).join('|')

  const fit = () => {
    const m = map.current
    if (!m) return
    if (shown.length > 1) m.fitBounds(L.latLngBounds(shown.map(p => [p.lat, p.lng])), { padding: [48, 48], maxZoom: 15 })
    else if (shown.length === 1) m.setView([shown[0].lat, shown[0].lng], single)
    else { const c = center && Number.isFinite(center.lat) ? center : ALGIERS; m.setView([c.lat, c.lng], 12) }
  }

  useEffect(() => {
    const m = L.map(el.current, { scrollWheelZoom: false, zoomSnap: 0.5 })
    L.tileLayer('https://tile.openstreetmap.org/{z}/{x}/{y}.png', { maxZoom: 19, attribution: '© <a href="https://www.openstreetmap.org/copyright" target="_blank" rel="noreferrer">OpenStreetMap</a> contributors' }).addTo(m)
    layer.current = L.layerGroup().addTo(m)
    map.current = m
    // Wheel zoom only once the user engages with the map, so page scrolling is never hijacked.
    m.on('click focus', () => m.scrollWheelZoom.enable())
    m.on('blur mouseout', () => m.scrollWheelZoom.disable())
    const ro = new ResizeObserver(() => m.invalidateSize())
    ro.observe(el.current)
    // Leaflet finishes zoom animations on a 250 ms timer: removing the map earlier throws (_leaflet_pos), so tear down after it.
    return () => { ro.disconnect(); map.current = null; m.stop(); setTimeout(() => m.remove(), 300) }
  }, [])

  useEffect(() => {
    const g = layer.current
    g.clearLayers()
    shown.forEach(p => {
      const on = p.id === selected
      const mk = L.marker([p.lat, p.lng], { icon: icon(p.type, on), title: p.label || p.id, alt: p.label || p.id, riseOnHover: true, zIndexOffset: on ? 1000 : 0 })
      mk.on('click', () => pick.current?.(p.id))
      mk.addTo(g)
    })
  }, [key, selected])

  useEffect(fit, [key])

  return <div className={`lf ${className}`}>
    <div ref={el} className="lf-map" role="region" aria-label={label} />
    <button type="button" className="lf-fit" onClick={fit} aria-label="Recenter map" title="Recenter map"><Icon n="center_focus_strong" /></button>
  </div>
}
