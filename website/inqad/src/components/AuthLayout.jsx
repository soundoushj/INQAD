export const AuthBar = ({ actions }) => <header className="acc-bar">
  <a className="acc-brand" href="#/"><img src="/img/logo.png" alt="" /></a>
  <div>{actions}</div>
</header>

export default function AuthLayout({ actions, icon, title, text, children }) {
  return <div className="acc">
    <AuthBar actions={actions} />
    <main>
      <div className="acc-card">
        {icon}
        <h1>{title}</h1>
        <p className="acc-text">{text}</p>
        {children}
      </div>
    </main>
  </div>
}
