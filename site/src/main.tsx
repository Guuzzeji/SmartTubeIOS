import '@fontsource-variable/archivo/wdth.css'
import '@fontsource/instrument-serif/400.css'
import './style.css'
import { hydrate, render } from 'preact'
import { App } from './App'

if (typeof window !== 'undefined') {
  const root = document.getElementById('root')!
  // Only the production build is prerendered; the dev server sends an empty root.
  if (root.firstChild) hydrate(<App />, root)
  else render(<App />, root)
}

export async function prerender() {
  const { renderToString } = await import('preact-render-to-string')
  return { html: renderToString(<App />) }
}
