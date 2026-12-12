import { useEffect, useState } from 'react'
import { Icon } from '../../components/ui'
import { Empty, HeaderSlot, Loading, Sel } from '../../components/adminBits'
import { getAdminStatistics, reportExportUrl } from '../../services/adminService'

const months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December']
const init = { view: 'year', year: '', month: 'all', area: 'all' }

export default function AdminStatistics({ notify, slot }) {
  const [d, setD] = useState(null)
  const [error, setError] = useState('')
  const [f, setF] = useState(init)
  // 'all' selections are sent as "no filter"; month only applies to the monthly view.
  const params = (x = f) => ({ view: x.view, year: x.year || undefined, month: x.view === 'month' && x.month !== 'all' ? x.month : undefined, area: x.area === 'all' ? undefined : x.area })
  const load = () => { setError(''); getAdminStatistics(params()).then(setD).catch(e => setError(e.message)) }
  useEffect(load, [f])
  if (!d) return <Loading error={error} retry={load} />
  const set = k => v => setF({ ...f, [k]: v })
  const year = f.year || String(d.year)
  const exp = format => window.open(reportExportUrl(format, { ...params(), year }), '_blank', 'noopener')
  return <>
    <HeaderSlot slot={slot}><button className="a-redbtn" onClick={() => exp('pdf')}><Icon n="picture_as_pdf" />Export PDF</button><button className="a-upd" onClick={() => exp('xlsx')}><Icon n="table_view" />Export Excel</button></HeaderSlot>
    <section className="d-card a-filters">
      <div><span>Period View</span><Sel label="Period view" value={f.view} onChange={v => setF({ ...f, view: v, month: 'all' })} options={[['year', 'By Year'], ['month', 'By Month']]} /></div>
      <div><span>Year</span><Sel label="Year" value={year} onChange={set('year')} options={d.years.map(y => [String(y), String(y)])} /></div>
      <div><span>Month</span><Sel label="Month" value={f.month} onChange={v => setF({ ...f, month: v, view: v === 'all' ? 'year' : 'month' })} options={[['all', 'All Months'], ...months.map((m, i) => [String(i + 1), m])]} /></div>
      <div><span>Municipality Area</span><Sel label="Municipality area" value={f.area} onChange={set('area')} options={[['all', 'All Areas'], ...d.areas.map(a => [a, a])]} /></div>
      <button className="a-upd ghost" onClick={() => setF(init)}><Icon n="restart_alt" />Reset</button>
    </section>
    <div className="a-kpis five">{d.stats.map(([l, v, t]) => <article key={l} className="d-card"><p className={t}>{l}</p><strong>{v}</strong></article>)}</div>
    <div className="a-eq">
      <section className="d-card a-pad"><h2 className="a-h2">Assistance Requests by Category ({d.year})</h2>
        {!d.categories.length && <p className="a-box a-gap">No assistance requests in this period.</p>}
        <div className="a-bars">{d.categories.map(c => <div key={c.name}><p><span>{c.name}</span><b>{c.count} ({c.pct}%)</b></p><i className={c.tone}><u style={{ width: `${Math.min(100, c.pct)}%` }} /></i></div>)}</div></section>
      <section className="d-card a-pad"><div className="a-head"><h2 className="a-h2">Organization Performance ({d.year})</h2><span className="a-txt">Approved partners</span></div>
        <div className="d-scroll"><table className="d-table a-table slim"><thead><tr><th>Organization</th><th>Received</th><th>Fulfilled</th><th className="end">Units Delivered</th></tr></thead>
          <tbody>{d.organizations.map(o => <tr key={o.name}><td data-l="Organization">{o.name}</td><td data-l="Received">{o.received}</td><td data-l="Fulfilled">{o.fulfilled}</td><td data-l="Units Delivered" className="end"><span className="mono">{o.value}</span></td></tr>)}
            {!d.organizations.length && <Empty cols={4}>No organization activity in this period.</Empty>}</tbody></table></div></section>
    </div>
  </>
}
