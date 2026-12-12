# INQAD (إنقاذ) — landing page

React + Vite. Requires Node 18+.

    npm install
    npm run dev       # development
    npm run build     # production build in dist/
    npm run preview

## Connecting the News API
1. Copy `.env.example` to `.env.local`.
2. Set `VITE_NEWS_API_URL` to your endpoint, then restart.
3. Adjust `mapArticle` in `src/services/newsService.js` to match the response.
   Expected: an array, `{ articles: [] }` or `{ data: [] }`.

**Secret keys:** never put one in a `VITE_` variable or in this URL; it is visible to visitors.
If your provider needs a key, host a small proxy or serverless function that keeps the key
in a server environment variable, calls the provider (query Algeria and worldwide
emergencies) and returns the JSON. Set `VITE_NEWS_API_URL` to that proxy and allow your
site's origin (CORS). Without a URL, labelled sample data is shown.

## Other notes
- Hero visual: replace the `<img className="phones">` in `src/components/Hero.jsx`.
- App links: `VITE_APP_DOWNLOAD_URL` (hero and Google Play), `VITE_APP_STORE_URL` (App Store).
- Contact form validates, then opens the visitor's email app (no backend).
- Pages: `#/` landing, `#/login` sign in, `#/reset-password`. `#/sign-up` association registration (4 steps).
- Authentication: set `VITE_AUTH_API_URL`, then adapt `src/services/authService.js`.
  Assumed contract: `POST /auth/login {email,password,remember,role}` (role: `association` | `apc`) and
  `POST /auth/password-reset {email}`; errors may return `{message}`.
  Cookies are sent (`credentials: 'include'`), so the server needs matching CORS settings
  and should set an HttpOnly session cookie.
  Dashboard (`#/dashboard`, `/requests`): `src/services/dashboardService.js` documents the endpoints
  (`GET /organization/dashboard`, `POST /organization/requests/:id/respond`, `POST /auth/logout`).
  Without `VITE_AUTH_API_URL` labelled sample data from `src/config/dashboardSample.js` is shown.
  A 401 response redirects to `#/login`.
  Resources & Aid (`/resources`, `/resources/new`) and Association Profile (`/profile`) use the same endpoint plus
  `POST /organization/resources`, `POST /organization/resources/:id/adjust {delta}` and `PUT /organization/profile`
  (shapes in `dashboardService.js`; form options in `src/config/dashboardOptions.js`).
  Sign Up: `registerAssociation` in the same file sends `POST /auth/register-association` as
  `multipart/form-data` (text fields + the 5 files `receipt`, `statutes`, `constitutiveMinutes`,
  `addressProof`, `boardList`) and reads `{ reference }` from the response. Access stays locked
  until the APC administrator approves. Nothing is stored in the browser by this code.
- Images in `public/img` are crops of the design screenshot. Replace them with
  licensed originals before publishing (including the About illustration).
- Fonts and icons load from Google Fonts.
- APC Admin Dashboard (`#/admin`, `/requests`, `/beneficiaries`; other sections show a placeholder), reached via Sign In → APC Admin. Endpoints and response shapes are documented in `src/services/adminService.js`; sample data in `src/config/adminSample.js` shows while `VITE_AUTH_API_URL` is unset. The activity map uses OpenStreetMap tiles with pins placed from lat/lng.
