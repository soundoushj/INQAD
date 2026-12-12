import { useEffect, useState } from 'react'
import { fetchNews, CATEGORIES } from '../services/newsService'

function Card({ a, featured }) {
  const [more, setMore] = useState(false)
  const d = new Date(a.date)
  return <article className="card">
    <div className="photo">{a.image && <img src={a.image} alt="" loading="lazy" onError={e => { e.currentTarget.style.display = 'none' }} />}{featured && <span>Featured</span>}</div>
    <div className="body">
      <div className="meta"><b className={`tag ${a.category}`}>{a.category}</b>
        <time>{isNaN(d) ? '' : d.toLocaleDateString('en-GB', { day: '2-digit', month: 'short', year: 'numeric' })}</time></div>
      <h3>{a.title}</h3>
      <p className={more ? '' : 'clamp'}>{a.description}</p>
      <footer><span>{a.source}</span>
        {a.url ? <a href={a.url} target="_blank" rel="noreferrer">Read More →</a>
          : <button aria-expanded={more} onClick={() => setMore(!more)}>{more ? 'Show less' : 'Read More →'}</button>}</footer>
    </div>
  </article>
}

export default function News() {
  const [state, setState] = useState({ status: 'loading', items: [] })
  const [cat, setCat] = useState('All')
  const [q, setQ] = useState('')
  const [attempt, setAttempt] = useState(0)
  useEffect(() => {
    const c = new AbortController()
    setState({ status: 'loading', items: [] })
    fetchNews(c.signal).then(items => setState({ status: 'ok', items }))
      .catch(e => e.name !== 'AbortError' && setState({ status: 'error', items: [] }))
    return () => c.abort()
  }, [attempt])
  const list = state.items.filter(a => (cat === 'All' || a.category === cat) && `${a.title} ${a.description} ${a.source}`.toLowerCase().includes(q.toLowerCase()))
  return <section id="news" className="news"><div className="wrap">
    <div className="head">
      <h2>Latest Emergency Updates</h2>
      <div className="filters">
        <input type="search" placeholder="Search news" aria-label="Search news" value={q} onChange={e => setQ(e.target.value)} />
        {['All', ...CATEGORIES].map(c => <button key={c} aria-pressed={cat === c} onClick={() => setCat(c)}>{c === 'All' ? 'All Updates' : c}</button>)}
      </div>
    </div>
    {state.status === 'loading' && <p className="state" role="status">Loading updates…</p>}
    {state.status === 'error' && <div className="state" role="alert">Updates could not be loaded. <button onClick={() => setAttempt(attempt + 1)}>Try again</button></div>}
    {state.status === 'ok' && !list.length && <p className="state">{state.items.length ? 'No updates match. Try another category or search.' : 'No emergency updates have been published yet.'}</p>}
    <div className="grid3">{list.map((a, i) => <Card key={a.id} a={a} featured={i === 0} />)}</div>
  </div></section>
}
