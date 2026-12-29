import preact from '@preact/preset-vite'
import tailwindcss from '@tailwindcss/vite'
import { defineConfig } from 'vite'

// GitHub Pages serves the project site from /<repo>/.
export default defineConfig({
  base: '/UncTube/',
  plugins: [
    tailwindcss(),
    preact({ prerender: { enabled: true, renderTarget: '#root' } }),
  ],
})
