import { asset } from './content'

/** Real images in public/memes, with their pixel sizes. `moves` has a -still version for reduced motion. */
const MEMES = {
  'all-your-base': { w: 320, h: 224 },
  badgers: { w: 371, h: 269, moves: true },
  banana: { w: 312, h: 304, moves: true },
  cd: { w: 440, h: 438 },
  cheezburger: { w: 273, h: 398 },
  clippy: { w: 130, h: 308 },
  'dancing-baby': { w: 200, h: 235 },
  'dramatic-chipmunk': { w: 335, h: 297 },
  duckroll: { w: 282, h: 225 },
  'hampster-dance': { w: 300, h: 80 },
  'keyboard-cat': { w: 262, h: 200 },
  'nyan-cat': { w: 410, h: 220 },
  orly: { w: 300, h: 284 },
  rage: { w: 400, h: 327 },
  razr: { w: 386, h: 460 },
  trollface: { w: 386, h: 316 },
} satisfies Record<string, { w: number; h: number; moves?: boolean }>

export type MemeName = keyof typeof MEMES

/** Decorative, so no alt text. */
export function Meme({ name, class: cls = 'h-auto w-full', lazy }: { name: MemeName; class?: string; lazy?: boolean }) {
  const { w, h, moves }: { w: number; h: number; moves?: boolean } = MEMES[name]
  return (
    <picture>
      {moves && <source media="(prefers-reduced-motion: reduce)" srcset={asset(`memes/${name}-still.webp`)} />}
      <img src={asset(`memes/${name}.webp`)} alt="" width={w} height={h} loading={lazy ? 'lazy' : undefined} draggable={false} class={`block ${cls}`} />
    </picture>
  )
}
