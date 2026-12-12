// Landing-page news. Defaults to the INQAD backend (GET /news, articles published by APC admins).
import { API_URL } from '../config/api'
const NEWS_URL = import.meta.env.VITE_NEWS_API_URL || `${API_URL}/news`
export const CATEGORIES = ['Earthquake', 'Floods', 'Wildfires']
const fallbackImage = { Earthquake: '/img/quake.jpg', Floods: '/img/flood.jpg', Wildfires: '/img/fire.jpg' }

// Accepts the INQAD shape and common news-API shapes.
const mapArticle = (a, i) => {
  const category = CATEGORIES.find(c => c.toLowerCase() === String(a.category || '').toLowerCase())
    || CATEGORIES.find(c => new RegExp(c.replace(/s$/, ''), 'i').test(`${a.category} ${a.title} ${a.description}`)) || 'Other'
  return {
    id: a.id || a.url || i, title: a.title || 'Untitled', description: a.description || '',
    image: a.image || a.urlToImage || fallbackImage[category] || '', date: a.date || a.publishedAt || '',
    source: a.source?.name || a.source || '', url: /^https?:/.test(a.url || '') ? a.url : '', category,
  }
}

export async function fetchNews(signal) {
  const res = await fetch(NEWS_URL, { signal })
  if (!res.ok) throw new Error(`News request failed (${res.status})`)
  const data = await res.json()
  const list = Array.isArray(data) ? data : data.articles || data.data || []
  return list.map(mapArticle)
}
