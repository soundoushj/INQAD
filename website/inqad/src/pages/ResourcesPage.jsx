import { Icon } from '../components/ui'
import { stockLabels } from '../config/dashboardOptions'

export default function ResourcesPage({ resources, onAdjust, busyId, apcName }) {
  return <>
    <section className="d-card">
      <div className="d-card-head row line">
        <div><h2>Available Relief Stock</h2><p>Inventory visible to {apcName && apcName !== 'Unassigned' ? apcName : 'your APC'} when requesting specific donations.</p></div>
        <a className="btn primary d-add" href="#/dashboard/resources/new"><Icon n="add" />Add Resource</a>
      </div>
      {!resources.length && <p className="d-empty">No relief stock registered yet. Add your first resource so your APC can plan donation requests.</p>}
      <div className="d-tiles">{resources.map(r => <article key={r.id} className="d-tile">
        <div><h3>{r.shortName || r.name}</h3><span className={`d-badge sm ${r.status}`}>{stockLabels[r.status]}</span></div>
        <strong>{r.units}</strong><p>{r.depot}</p>
      </article>)}</div>
    </section>
    <section className="d-card">
      <div className="d-card-head"><h2>Warehouse Stock Ledger</h2><p>Adjust quantities as donations are allocated to accepted APC requests.</p></div>
      <div className="d-scroll"><table className="d-table">
        <thead><tr><th>Item</th><th>Category</th><th>Depot</th><th>Available Units</th><th>Status</th><th className="end">Adjust</th></tr></thead>
        <tbody>
          {resources.map(r => <tr key={r.id}>
            <td data-l="Item"><strong>{r.name}</strong></td>
            <td data-l="Category" className="mut">{r.category}</td>
            <td data-l="Depot" className="mut">{r.depot}</td>
            <td data-l="Available Units"><b className="mono">{r.units}</b></td>
            <td data-l="Status"><span className={`d-badge ${r.status}`}>{stockLabels[r.status]}</span></td>
            <td data-l="Adjust" className="end"><div className="d-resp tight">
              {[-10, 10].map(n => <button key={n} className="d-adj" disabled={busyId === r.id || (n < 0 && r.units <= 0)} aria-label={`${n > 0 ? 'Add' : 'Remove'} 10 units of ${r.name}`} onClick={() => onAdjust(r.id, n)}>{n > 0 ? '+10' : '-10'}</button>)}
            </div></td>
          </tr>)}
          {!resources.length && <tr className="empty"><td colSpan={6}>No resources registered yet.</td></tr>}
        </tbody>
      </table></div>
    </section>
  </>
}
