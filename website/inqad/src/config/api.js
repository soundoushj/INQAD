// Backend base URL (public value). Defaults to the same-origin /api/v1, proxied to the API by `npm run dev` (see vite.config.js).
export const API_URL = (import.meta.env.VITE_AUTH_API_URL || '/api/v1').replace(/\/$/, '')
