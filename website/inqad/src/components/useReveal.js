import { useEffect } from 'react'
const TARGETS = '.news .head, .grid3, .about .wrap > *, .features .wrap > h2, .fgrid > *, .how .wrap > h2, .how li, .contact .wrap > *'

// Fades sections in once as they scroll into view, then removes its classes.
export default function useReveal() {
  useEffect(() => {
    if (!window.IntersectionObserver || window.matchMedia('(prefers-reduced-motion: reduce)').matches) return
    const els = [...document.querySelectorAll(TARGETS)]
    const clean = el => el.classList.remove('reveal', 'in')
    const io = new IntersectionObserver(entries => entries.forEach(({ target, isIntersecting }) => {
      if (!isIntersecting) return
      target.classList.add('in')
      io.unobserve(target)
      setTimeout(clean, 700, target)
    }), { rootMargin: '0px 0px -40px' })
    els.forEach(el => { el.classList.add('reveal'); io.observe(el) })
    return () => { io.disconnect(); els.forEach(clean) }
  }, [])
}
