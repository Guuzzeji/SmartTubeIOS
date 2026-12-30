import type { ComponentChildren } from 'preact'
import { useRef, useState } from 'preact/hooks'
import { Break, Phone } from './Break'
import { ALTSTORE, asset, FAQ, FEATURES, MARQUEE, NIGHTLY, REPO, SIDESTORE, SOURCE, STEPS } from './content'
import { Meme, type MemeName } from './memes'
import * as S from './stickers'

/** Decorative. A mouse can drag it; a tap makes it wiggle, so touch scrolling still works. */
function Sticker({ children, class: cls = '', r = 0 }: { children: ComponentChildren; class?: string; r?: number }) {
  const spot = useRef({ x: 0, y: 0 })
  const onPointerDown = (event: PointerEvent) => {
    const el = event.currentTarget as HTMLElement
    if (event.pointerType !== 'mouse') {
      if (!matchMedia('(prefers-reduced-motion: reduce)').matches)
        el.animate({ transform: ['none', 'rotate(9deg)', 'rotate(-8deg)', 'rotate(4deg)', 'none'] }, 420)
      return
    }
    event.preventDefault()
    const start = { x: event.clientX - spot.current.x, y: event.clientY - spot.current.y }
    el.setPointerCapture(event.pointerId)
    el.style.zIndex = '40'
    const move = (e: PointerEvent) => {
      spot.current = { x: e.clientX - start.x, y: e.clientY - start.y }
      el.style.translate = `${spot.current.x}px ${spot.current.y}px`
    }
    el.addEventListener('pointermove', move)
    el.addEventListener('lostpointercapture', () => el.removeEventListener('pointermove', move), { once: true })
  }
  return (
    <div aria-hidden="true" class={`sticker ${cls}`} style={{ '--r': `${r}deg` }} onPointerDown={onPointerDown}>
      {children}
    </div>
  )
}

/** Letters get lighter near the mouse, like the site this layout tips its hat to. */
function Letters({ text }: { text: string }) {
  return (
    <>
      {[...text].map((letter, i) => (
        <span key={i} data-letter>
          {letter}
        </span>
      ))}
    </>
  )
}

function thinOut(event: PointerEvent) {
  if (event.pointerType !== 'mouse') return
  for (const el of (event.currentTarget as HTMLElement).querySelectorAll<HTMLElement>('[data-letter]')) {
    const { left, top, width, height } = el.getBoundingClientRect()
    const distance = Math.hypot(event.clientX - left - width / 2, event.clientY - top - height / 2)
    el.style.fontWeight = String(Math.round(250 + 550 * Math.min(1, distance / 320)))
  }
}

function Scribble({ class: cls = '' }: { class?: string }) {
  return (
    <svg viewBox="0 0 300 20" preserveAspectRatio="none" class={`scribble pointer-events-none absolute left-0 overflow-visible h-[0.6em] w-full ${cls}`} aria-hidden="true">
      <path pathLength="1" d="M4 12 C60 4 140 4 292 7 C210 8 110 10 40 16" fill="none" stroke="currentColor" stroke-width="5" stroke-linecap="round" stroke-linejoin="round" />
    </svg>
  )
}

/** Ragged paper edge. Overlaps the section above it by a pixel so no seam shows. */
function Torn({ class: cls }: { class: string }) {
  const points = Array.from({ length: 61 }, (_, i) => `${i * 20},${8 + ((i * 37) % 17) + (i % 2) * 7}`)
  return (
    <svg viewBox="0 0 1200 40" preserveAspectRatio="none" class={`absolute inset-x-0 bottom-full -mb-px h-5 w-full md:h-8 ${cls}`} aria-hidden="true">
      <polygon points={`0,40 ${points.join(' ')} 1200,40`} fill="currentColor" />
    </svg>
  )
}

function Nav() {
  const link = 'px-2 py-3 hover:text-red'
  return (
    <header class="pointer-events-none fixed inset-x-0 top-0 z-50 flex items-start justify-between p-4 text-sm font-bold uppercase md:px-8 md:py-5 [&>*]:pointer-events-auto">
      <a href="#top" class="flex items-center gap-2 rounded-l-[10px] bg-white pr-3 font-extrabold">
        <img src={asset('logo.svg')} alt="" width="44" height="44" class="size-11" />
        UncTube
      </a>
      <nav aria-label="Page" class="hidden bg-white px-2 [font-stretch:85%] md:flex">
        <a class={link} href="#why">Why</a>
        <a class={link} href="#app">The app</a>
        <a class={link} href="#faq">FAQ</a>
      </nav>
      <a href="#install" class="flex items-center gap-2 bg-white px-4 py-3 hover:bg-ink hover:text-white">
        <span class="size-2 rounded-full bg-red" aria-hidden="true" />
        Get it
      </a>
    </header>
  )
}

function Hero() {
  return (
    <div id="top" class="relative flex min-h-svh flex-col overflow-hidden pt-24">
      <div class="relative flex flex-1 flex-col items-center justify-center px-4 pt-28 pb-36 text-center md:py-10">
        <p class="thin text-3xl leading-none md:text-4xl">
          The YouTube app for iPhone,
          <br />
          minus the Shorts
        </p>
        <h1
          class="display mt-5 text-[21.5vw] whitespace-nowrap md:text-[min(12.4vw,25svh)]"
          aria-label="YouTube peaked in 2011"
          onPointerMove={thinOut}
        >
          <span class="block md:inline"><Letters text="YouTube" /></span>{' '}
          <span class="block md:inline"><Letters text="peaked" /></span>{' '}
          <span class="block"><Letters text="in" /> <span class="thin">2011</span></span>
        </h1>
        <div class="mt-8 flex flex-wrap items-center justify-center gap-3">
          <a href={ALTSTORE} class="btn hidden bg-red text-white hover:bg-ink pointer-coarse:inline-flex">Add to AltStore</a>
          <a href="#install" class="btn bg-red text-white hover:bg-ink pointer-coarse:hidden">Get it for iPhone</a>
          <a href={REPO} class="btn bg-white hover:bg-ink hover:text-white">View on GitHub</a>
        </div>
        <p class="mt-4 text-sm">Free and open source. Needs iOS 26 or later.</p>

        <Sticker r={-11} class="absolute top-0 left-3 w-20 md:top-[2%] md:left-[7%] md:w-48"><Meme name="rage" /></Sticker>
        <Sticker r={9} class="absolute -top-1 right-3 w-24 md:top-[3%] md:right-[8%] md:w-52"><S.First /></Sticker>
        <Sticker r={7} class="absolute bottom-2 left-4 w-20 md:bottom-[8%] md:left-[10%] md:w-44"><Meme name="banana" /></Sticker>
        <Sticker r={-8} class="absolute right-4 bottom-4 w-24 md:right-[9%] md:bottom-[9%] md:w-44"><Meme name="cd" /></Sticker>
        <Sticker r={-6} class="absolute bottom-[1%] left-[27%] hidden w-32 lg:block"><S.P240 /></Sticker>
      </div>

      <div class="display overflow-hidden bg-ink py-3 text-3xl text-paper md:text-5xl">
        <div class="marquee flex w-max">
          {[0, 1].map((copy) => (
            <ul key={copy} class="flex shrink-0" aria-hidden={copy === 1}>
              {MARQUEE.map(([line, meme], i) => (
                <li key={line} class={`flex items-center pr-8 whitespace-nowrap ${i % 2 ? 'thin' : ''}`}>
                  {line}
                  <Meme name={meme} class="ml-8 h-14 w-auto max-w-none md:h-20" />
                </li>
              ))}
            </ul>
          ))}
        </div>
      </div>
    </div>
  )
}

function Manifesto() {
  return (
    <section class="relative bg-ink text-paper">
      <Torn class="text-ink" />
      <div class="halftone pointer-events-none absolute inset-y-0 right-0 w-1/2 text-white/15 [mask-image:linear-gradient(to_left,black,transparent)]" />
      <div class="relative mx-auto grid max-w-[1500px] items-center gap-12 px-5 py-24 md:grid-cols-2 md:px-8 md:py-36">
        <div>
          <h2 class="display text-[17vw] md:text-[7.4vw]">
            They rent
            <br />
            you the <span class="thin">icon.</span>
          </h2>
          <div class="mt-8 max-w-[34rem] space-y-5 text-lg md:text-xl">
            <p>
              In December 2026 YouTube brought back its 2007 iPhone icon. For Premium subscribers. The old look is now a
              perk you pay for every month.
            </p>
            <p>
              So we rebuilt the part that mattered: open the app, pick a video, watch it. No endless swiping. No Shorts.
              No ad before the ad.
            </p>
            <p>
              And MrBeast, nothing personal, but we miss when a video was some guy, a webcam and a bad idea. It didn’t
              need a countdown, a private island and a face like a surprised goldfish.
            </p>
          </div>
          <p class="display relative mt-10 inline-block text-4xl md:text-6xl">
            Unc remembers
            <Scribble class="top-full text-red" />
          </p>
        </div>
        <Sticker r={3} class="mx-auto w-full max-w-[34rem]"><S.FingerUnc /></Sticker>
      </div>
    </section>
  )
}

function Showcase() {
  return (
    <section id="app" class="relative px-3 pt-24 pb-10 md:px-8 md:pt-36">
      <h2 class="display mb-12 text-center text-[17vw] md:mb-20 md:text-[11vw]">
        Old soul, <span class="thin">new phone</span>
      </h2>
      {FEATURES.map((feature, i) => (
        <article
          key={feature.shot}
          class={`sticky mx-auto mb-6 grid h-[82svh] max-h-[780px] min-h-[540px] max-w-[1400px] grid-rows-[auto_1fr] overflow-hidden shadow-[0_-8px_24px_-12px_rgb(0_0_0/0.4)] md:grid-cols-[1.2fr_1fr] md:grid-rows-1 ${feature.tone}`}
          style={{ top: `calc(4.75rem + ${i * 0.75}rem)` }}
        >
          <div class="flex flex-col justify-between gap-5 p-6 md:p-12">
            <h3 class="display text-[13.5vw] md:text-[6.2vw]">
              {feature.title[0]}
              <br />
              <span class="thin">{feature.title[1]}</span>
            </h3>
            <p class="max-w-[30rem] text-base md:text-xl">{feature.body}</p>
          </div>
          <div class="relative">
            <div class="absolute top-2 left-1/2 w-[min(58%,17rem)] -translate-x-1/2 rotate-2 md:top-14 md:w-[min(74%,21rem)]">
              <Phone shot={feature.shot} alt={feature.alt} />
              <span class="tape -top-3 left-1/2 -translate-x-1/2 -rotate-6" />
            </div>
          </div>
        </article>
      ))}
    </section>
  )
}

function Wall() {
  const wall: [MemeName | (() => preact.JSX.Element), string, number][] = [
    [S.DearMrBeast, 'w-44 md:w-80', -5],
    ['cheezburger', 'w-28 md:w-48', 6],
    [S.FiveStars, 'w-44 md:w-80', -3],
    ['razr', 'w-28 md:w-48', 8],
    ['trollface', 'w-32 md:w-60', -8],
    [S.Construction, 'w-44 md:w-80', 4],
    ['orly', 'w-32 md:w-56', -6],
    [S.Buffering, 'w-28 md:w-44', 7],
    ['banana', 'w-32 md:w-56', -7],
    ['all-your-base', 'w-44 md:w-80', 3],
    [S.SadUnc, 'w-32 md:w-52', -6],
    ['rage', 'w-36 md:w-64', 7],
    [S.VisitorCounter, 'w-44 md:w-80', -4],
    ['clippy', 'w-20 md:w-32', 5],
    [S.First, 'w-36 md:w-60', -7],
    ['cd', 'w-28 md:w-52', 10],
    [S.NoShorts, 'w-28 md:w-48', -8],
    ['duckroll', 'w-36 md:w-64', 4],
    ['dancing-baby', 'w-24 md:w-44', -5],
    [S.P240, 'w-32 md:w-56', 5],
  ]
  return (
    <section class="relative overflow-hidden px-4 py-24 text-center md:py-36">
      <div class="halftone pointer-events-none absolute inset-0 text-ink/10 [mask-image:radial-gradient(closest-side,black,transparent)]" />
      <h2 class="display relative text-[17vw] md:text-[11vw]">
        Make a <span class="thin">mess</span>
      </h2>
      <p class="relative mt-4 text-lg">
        <span class="pointer-coarse:hidden">Drag the stickers around.</span>
        <span class="hidden pointer-coarse:inline">Poke the stickers.</span> Your mom can’t yell at you for this one.
      </p>
      <div class="relative mx-auto mt-14 flex max-w-[1240px] flex-wrap items-center justify-center gap-x-3 gap-y-5 md:gap-x-6 md:gap-y-4">
        {wall.map(([Art, width, r], i) => (
          <Sticker key={i} r={r} class={width}>
            {typeof Art === 'string' ? <Meme name={Art} lazy /> : <Art />}
          </Sticker>
        ))}
      </div>
    </section>
  )
}

function CopySource() {
  const [copied, setCopied] = useState(false)
  const copy = () =>
    navigator.clipboard.writeText(SOURCE).then(
      () => setCopied(true),
      () => setCopied(false), // the link stays visible and selectable
    )
  return (
    <div class="mt-6">
      <p class="mb-2 text-sm font-bold">Or paste this source link</p>
      <div class="flex max-w-[36rem] bg-white text-ink">
        <code class="min-w-0 flex-1 overflow-x-auto p-3 text-sm whitespace-nowrap select-all" tabIndex={0}>{SOURCE}</code>
        <button type="button" onClick={copy} class="btn min-w-24 shrink-0 bg-ink text-white hover:bg-acid hover:text-ink">
          <span aria-live="polite">{copied ? 'Copied' : 'Copy'}</span>
        </button>
      </div>
    </div>
  )
}

function Install() {
  return (
    <section id="install" class="relative scroll-mt-0 bg-red text-white">
      <Torn class="text-red" />
      <div class="mx-auto max-w-[1500px] px-5 py-24 md:px-8 md:py-32">
        <h2 class="display text-[17vw] md:text-[11vw]">
          Get it <span class="thin">off the books</span>
        </h2>
        <ol class="mt-12 grid gap-8 md:grid-cols-3">
          {STEPS.map((step, i) => (
            <li key={step.title} class="border-t-4 border-white pt-4">
              <span class="thin block text-7xl leading-none" aria-hidden="true">{i + 1}</span>
              <h3 class="display mt-3 text-4xl">{step.title}</h3>
              <p class="mt-3 max-w-[24rem] text-lg">{step.body}</p>
            </li>
          ))}
        </ol>
        <div class="mt-14 flex flex-wrap items-end justify-between gap-10">
          <div class="min-w-0">
            <div class="flex flex-wrap gap-3">
              <a href={ALTSTORE} class="btn bg-white text-ink hover:bg-ink hover:text-white">Add to AltStore</a>
              <a href={SIDESTORE} class="btn bg-white text-ink hover:bg-ink hover:text-white">Add to SideStore</a>
              <a href="https://altstore.io" class="btn underline underline-offset-4 hover:bg-ink">Get AltStore first</a>
            </div>
            <CopySource />
            <p class="mt-6">
              Want every change first, bugs included? Get the{' '}
              <a class="font-bold underline underline-offset-4 hover:text-ink" href={NIGHTLY}>nightly build</a>.
            </p>
          </div>
          <div class="relative hidden rotate-2 bg-paper p-5 text-center text-ink md:block pointer-coarse:hidden">
            <span class="tape -top-3 left-1/2 -translate-x-1/2 -rotate-3" />
            <img src={asset('qr.svg')} alt="QR code that opens this page on your iPhone" width="168" height="168" loading="lazy" />
            <p class="mt-3 text-sm font-bold">On a computer? Scan me.</p>
          </div>
        </div>
      </div>
    </section>
  )
}

function Faq() {
  return (
    <section id="faq" class="mx-auto grid max-w-[1500px] gap-10 px-5 py-24 md:grid-cols-[1fr_1.3fr] md:px-8 md:py-36">
      <h2 class="display text-[17vw] md:text-[8vw]">
        Ask <span class="thin">Unc</span>
      </h2>
      <div class="border-t-2 border-ink">
        {FAQ.map(([question, answer]) => (
          <details key={question} class="group border-b-2 border-ink">
            <summary class="flex cursor-pointer list-none items-center justify-between gap-4 py-5 text-xl font-bold hover:text-red md:text-2xl [&::-webkit-details-marker]:hidden">
              {question}
              <span class="thin text-4xl leading-none group-open:rotate-45" aria-hidden="true">+</span>
            </summary>
            <p class="max-w-[38rem] pb-6 text-lg">{answer}</p>
          </details>
        ))}
      </div>
    </section>
  )
}

function Footer() {
  const links = [
    ['GitHub', REPO],
    ['Releases', `${REPO}/releases`],
    ['Report a bug', `${REPO}/issues`],
    ['Privacy', `${REPO}/blob/master/PRIVACY_POLICY.md`],
    ['License', `${REPO}/blob/master/LICENSE`],
  ]
  return (
    <footer class="relative overflow-hidden bg-ink text-paper">
      <div class="mx-auto max-w-[1500px] px-5 pt-20 pb-8 md:px-8 md:pt-28">
        <div class="flex items-end justify-between gap-6">
          <p class="display text-[24vw] md:text-[19vw]">
            Unc <span class="thin">out</span>
          </p>
          <img src={asset('logo.svg')} alt="" width="220" height="220" loading="lazy" class="mb-[2vw] hidden w-[15vw] -rotate-6 md:block" />
        </div>
        <ul class="mt-10 flex flex-wrap gap-x-6 gap-y-1 font-bold">
          {links.map(([label, href]) => (
            <li key={label}><a class="inline-block py-2 hover:text-acid" href={href}>{label}</a></li>
          ))}
        </ul>
        <p class="mt-8 max-w-[52rem] text-sm text-paper/70">
          UncTube is a fork of <a class="underline" href="https://github.com/milika/SmartTubeIOS">SmartTubeIOS</a> by Milika
          Delic, inspired by <a class="underline" href="https://github.com/yuliskov/SmartTube">SmartTube</a> for Android. It is
          not affiliated with YouTube, Google, Apple or MrBeast. App screenshots show videos by Blender Studio and NASA. Photo of the original YouTube app by <a class="underline" href="https://macmost.com/iphone-you-tube-application.html">MacMost</a>. Memes belong to the people
          who made the internet fun.
        </p>
      </div>
    </footer>
  )
}

const STRUCTURED = JSON.stringify([
  {
    '@context': 'https://schema.org',
    '@type': 'SoftwareApplication',
    name: 'UncTube',
    description: 'A free, open-source YouTube app for iPhone with no Shorts and no ads, styled after the classic 2011 app.',
    url: 'https://guuzzeji.github.io/UncTube/',
    image: 'https://guuzzeji.github.io/UncTube/og.png',
    screenshot: FEATURES.map((f) => `https://guuzzeji.github.io/UncTube/shots/${f.shot}.webp`),
    applicationCategory: 'MultimediaApplication',
    operatingSystem: 'iOS 26 or later',
    offers: { '@type': 'Offer', price: '0', priceCurrency: 'USD' },
    downloadUrl: `${REPO}/releases/latest`,
    license: 'https://www.gnu.org/licenses/gpl-3.0.html',
    sameAs: REPO,
  },
  {
    '@context': 'https://schema.org',
    '@type': 'FAQPage',
    mainEntity: FAQ.map(([name, text]) => ({ '@type': 'Question', name, acceptedAnswer: { '@type': 'Answer', text } })),
  },
])

export function App() {
  return (
    <>
      <script type="application/ld+json" dangerouslySetInnerHTML={{ __html: STRUCTURED }} />
      <Nav />
      <main>
        <Hero />
        <Break />
        <Manifesto />
        <Showcase />
        <Wall />
        <Install />
        <Faq />
      </main>
      <Footer />
    </>
  )
}
