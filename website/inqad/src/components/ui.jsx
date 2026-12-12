export const Icon = ({ n }) => <span className="ms" aria-hidden="true">{n}</span>
export const go = id => document.getElementById(id)?.scrollIntoView({ behavior: 'smooth' })
