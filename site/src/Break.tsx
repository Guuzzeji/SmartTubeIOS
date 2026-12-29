import { useEffect, useRef } from 'preact/hooks'
import { asset } from './content'

/** The body is drawn; the screen is a real photo of the original app, by MacMost (macmost.com). */
function OldPhone() {
  return (
    <svg viewBox="0 0 320 604" class="block h-auto w-full">
      <defs>
        <linearGradient id="chrome" x2="1" y2="1">
          <stop stop-color="#fafafa" />
          <stop offset=".35" stop-color="#8d9197" />
          <stop offset=".6" stop-color="#eceef0" />
          <stop offset="1" stop-color="#6f7379" />
        </linearGradient>
      </defs>
      <g id="old-phone">
      <rect x="1" y="1" width="318" height="602" rx="54" fill="url(#chrome)" />
      <rect x="9" y="9" width="302" height="586" rx="47" fill="#0b0b0c" />
      <rect x="130" y="46" width="60" height="9" rx="4.5" fill="#2c2d30" stroke="#55585d" />
      <circle cx="160" cy="545" r="29" fill="#0f0f10" stroke="#3a3b3f" stroke-width="2" />
      <rect x="150" y="535" width="20" height="20" rx="5" fill="none" stroke="#8b8d92" stroke-width="2" />
      <image href={asset('shots/old-youtube.webp')} x="26" y="92" width="268" height="402" preserveAspectRatio="none" />
      <path d="M26 92 H294 L150 494 H26Z" fill="#fff" opacity=".07" />
      </g>
    </svg>
  )
}

export function Phone({ shot, alt, eager }: { shot: string; alt: string; eager?: boolean }) {
  return (
    <div class="rounded-[16%/7.4%] bg-ink p-[3.4%] shadow-[0_0_0_2px_#6d6f73,0_24px_48px_-16px_rgb(0_0_0/0.5)]">
      <img
        src={asset(`shots/${shot}.webp`)}
        alt={alt}
        width="630"
        height="1368"
        loading={eager ? 'eager' : 'lazy'}
        decoding="async"
        class="block h-auto w-full rounded-[13.5%/6.3%]"
      />
    </div>
  )
}

type Point = [number, number]
const HIT: Point = [62, 36]
const RING: Point[] = [[38, 22], [57, 17], [80, 22], [84, 40], [79, 57], [58, 60], [38, 52], [33, 37]]
const EDGE: Point[] = [[0, 0], [48, 0], [100, 0], [100, 44], [100, 100], [55, 100], [0, 100], [0, 46]]

/** Height of the old phone for a width of 1; shard points are percentages of each side. */
const TALL = 604 / 320
const tall = ([x, y]: Point): Point => [x, y * TALL]

const SHARDS = EDGE.flatMap((edge, i) => {
  const next = (i + 1) % EDGE.length
  return [
    [HIT, RING[i], RING[next]],
    [RING[i], edge, EDGE[next], RING[next]],
  ]
}).map((points, i) => {
  const cx = points.reduce((sum, p) => sum + p[0], 0) / points.length
  const cy = points.reduce((sum, p) => sum + p[1], 0) / points.length
  const reach = i % 2 ? 4.2 : 6.5
  return {
    '--clip': `polygon(${points.map(([x, y]) => `${x}% ${y}%`).join(',')})`,
    '--o': `${cx}% ${cy}%`,
    '--dx': `${Math.round((cx - HIT[0]) * reach)}%`,
    '--dy': `${Math.round((cy - HIT[1]) * reach * 0.6 + 30)}%`,
    '--spin': `${(i % 3 ? 1 : -1) * (70 + ((i * 53) % 130))}deg`,
    '--s': `${1 + ((i * 7) % 5) / 6}`,
  }
})

export function Break() {
  const section = useRef<HTMLElement>(null)

  useEffect(() => {
    const el = section.current
    if (!el || CSS.supports('animation-timeline: view()')) return
    const scrub = () => {
      const { top, height } = el.getBoundingClientRect()
      el.style.setProperty('--p', String(Math.min(0.9999, Math.max(0, -top / (height - innerHeight)))))
    }
    scrub()
    addEventListener('scroll', scrub, { passive: true })
    addEventListener('resize', scrub)
    return () => {
      removeEventListener('scroll', scrub)
      removeEventListener('resize', scrub)
    }
  }, [])

  return (
    <section ref={section} class="break" id="why">
      <div class="break-stage">
        <h2 class="display text-[13vw] md:text-[5.3vw]">
          <span class="say say-before anim absolute top-[5.5rem] w-full text-center md:top-1/2 md:left-8 md:w-auto md:-translate-y-1/2 md:text-left">
            They had
            <br />
            it <span class="thin">right.</span>
          </span>{' '}
          <span class="say absolute top-[5.5rem] w-full text-center md:top-1/2 md:right-8 md:w-auto md:-translate-y-1/2 md:text-right">
            <span class="say-after anim block">
              So we broke
              <br />
              it <span class="thin">back.</span>
            </span>
          </span>
        </h2>
        <div class="phones">
          <div class="absolute inset-0 grid place-items-center pt-28 md:pt-12">
            <div class="new-phone anim w-(--w)">
              <Phone shot="subscriptions" alt="UncTube on a modern iPhone, showing a plain list of videos" eager />
            </div>
          </div>
          <div class="absolute inset-0 grid place-items-center pt-28 md:pt-12" role="img" aria-label="An original iPhone showing the Most Viewed list of the first YouTube app, with Evolution of Dance on top. As you scroll, it cracks apart.">
            <div class="old-shake anim relative w-(--w)">
              <div class="old-whole anim">
                <OldPhone />
              </div>
              <div class="shards absolute inset-0">
                {SHARDS.map((style, i) => (
                  <div key={i} class="shard anim" style={style}>
                    <svg viewBox="0 0 320 604" class="block w-full">
                      <use href="#old-phone" />
                    </svg>
                  </div>
                ))}
              </div>
              <svg class="cracks absolute inset-0 h-full w-full" viewBox={`0 0 100 ${100 * TALL}`} fill="none" stroke="#fff">
                {RING.map((ring, i) => (
                  <g key={i} stroke-width=".6">
                    <path class="crack anim" pathLength="1" d={`M${tall(HIT)} L${tall(ring)} L${tall(EDGE[i])}`} />
                    <path class="crack anim" pathLength="1" d={`M${tall(ring)} L${tall(RING[(i + 1) % RING.length])}`} />
                  </g>
                ))}
              </svg>
            </div>
          </div>
        </div>
      </div>
    </section>
  )
}
