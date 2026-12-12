import { features, steps } from '../config/content'
import { Icon } from './ui'
export const About = () => <section id="about" className="about"><div className="wrap">
  <img src="/img/about.jpg" alt="Emergency meeting illustration" />
  <div>
    <small>ABOUT US</small>
    <h2>Built so no distress call is lost<br />when networks go down.</h2>
    <p>During earthquakes, floods, or infrastructure blackouts, affected families struggle to reach help while humanitarian organizations lack real-time visibility into urgent needs. INQAD bridges that gap with a simple mobile app for citizens and a unified coordination hub for organizations and administrators.</p>
    <div className="mv">
      <article><h3>Our Mission</h3><p>Deliver reliable, offline-capable emergency communication and faster humanitarian relief coordination.</p></article>
      <article><h3>Our Vision</h3><p>A connected, resilient emergency response ecosystem across Algeria where every request reaches aid.</p></article>
    </div>
  </div>
</div></section>

export const Features = () => <section id="features" className="features"><div className="wrap center">
  <small>CORE CAPABILITIES</small><h2>Designed for clarity under pressure</h2>
  <div className="fgrid">{features.map(([t, tag, icon, d], i) => <article key={t} className={`f f${i + 1}`}>
    <strong aria-hidden="true">0{i + 1}</strong>
    <div className="top"><i><Icon n={icon} /></i><span>{tag}</span></div>
    <h3>{t}</h3><p>{d}</p>
    {i === 3 && <div className="bars" aria-hidden="true">{[22, 33, 27, 42, 47].map(h => <b key={h} style={{ height: h }} />)}</div>}
  </article>)}</div>
</div></section>

export const How = () => <section id="how" className="how"><div className="wrap center">
  <small>SYSTEM WORKFLOW</small><h2>How INQAD Works</h2>
  <ol>{steps.map(([t, icon, d], i) => <li key={t}>
    <div className="top"><b>{i + 1}</b><Icon n={icon} /></div><h3>{t}</h3><p>{d}</p>
  </li>)}</ol>
</div></section>
