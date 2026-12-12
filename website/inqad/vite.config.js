import { defineConfig, loadEnv } from 'vite'
import react from '@vitejs/plugin-react'
// Dev server forwards /api to the INQAD backend so the site works same-origin (cookies + CSRF Origin check).
export default defineConfig(({ mode }) => {
  const env = loadEnv(mode, process.cwd(), '')
  const target = env.VITE_DEV_API_PROXY || 'http://127.0.0.1:8000'
  return { plugins: [react()], server: { proxy: { '/api': { target, changeOrigin: true } } }, preview: { proxy: { '/api': { target, changeOrigin: true } } } }
})
