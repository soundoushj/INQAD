import { useEffect, useState } from 'react'
import Landing from './pages/Landing'
import Login from './pages/Login'
import ResetPassword from './pages/ResetPassword'
import SignUp from './pages/SignUp'
import Dashboard from './pages/Dashboard'
import AdminDashboard from './pages/AdminDashboard'
import useRoute from './components/useRoute'

export default function App() {
  const route = useRoute()
  const [msg, notify] = useState('')
  useEffect(() => { if (!msg) return; const t = setTimeout(() => notify(''), 3500); return () => clearTimeout(t) }, [msg])
  return <>
    {route === '#/login' ? <Login notify={notify} />
      : route.startsWith('#/reset-password') ? <ResetPassword route={route} />
      : route === '#/sign-up' ? <SignUp />
      : route.startsWith('#/admin') ? <AdminDashboard route={route} notify={notify} />
      : route.startsWith('#/dashboard') ? <Dashboard route={route} notify={notify} />
      : <Landing notify={notify} />}
    <div className="toast" role="status">{msg && <p>{msg}</p>}</div>
  </>
}
