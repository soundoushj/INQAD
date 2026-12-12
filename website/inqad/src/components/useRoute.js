import { useEffect, useState } from 'react'
// Minimal hash routing: "#/login", "#/reset-password", "#/sign-up", "#/dashboard[/requests|/resources[/new]|/profile]", "#/admin[/requests|/beneficiaries|...]", anything else is the landing page.
export default function useRoute() {
  const [route, setRoute] = useState(window.location.hash)
  useEffect(() => {
    const update = () => { setRoute(window.location.hash); window.scrollTo(0, 0) }
    window.addEventListener('hashchange', update)
    return () => window.removeEventListener('hashchange', update)
  }, [])
  return route
}
