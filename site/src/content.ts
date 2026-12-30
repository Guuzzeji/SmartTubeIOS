import type { MemeName } from './memes'

export const REPO = 'https://github.com/Guuzzeji/UncTube'
export const SOURCE = `${REPO}/releases/latest/download/altstore.json`
export const NIGHTLY = `${REPO}/releases/tag/nightly`
export const ALTSTORE = `altstore://source?url=${encodeURIComponent(SOURCE)}`
export const SIDESTORE = `sidestore://source?url=${encodeURIComponent(SOURCE)}`

export const asset = (name: string) => import.meta.env.BASE_URL + name

/** Each line of the marquee and the meme that follows it. */
export const MARQUEE: [string, MemeName][] = [
  ['No Shorts', 'nyan-cat'],
  ['No ads', 'trollface'],
  ['Five tabs', 'keyboard-cat'],
  ['Sorry, MrBeast', 'dramatic-chipmunk'],
  ['No members-only junk', 'hampster-dance'],
  ['Skips sponsors', 'badgers'],
  ['Free forever', 'banana'],
]

export const FEATURES = [
  {
    title: ['Five tabs.', 'That’s it.'],
    body: 'Featured, Popular, Subscriptions, Account, Search. Plain lists of videos. Shorts are filtered out of every feed.',
    shot: 'subscriptions',
    alt: 'UncTube Subscriptions tab with a plain list of videos',
    tone: 'bg-red text-white',
  },
  {
    title: ['Press play.', 'Leave.'],
    body: 'Picture in Picture, background audio and a mini player. Separate quality limits for Wi-Fi and cellular, so your data plan survives.',
    shot: 'watch',
    alt: 'UncTube watch page playing Wing It, a Blender open movie',
    tone: 'bg-acid text-ink',
  },
  {
    title: ['Skip the', '“quick word”.'],
    body: 'SponsorBlock jumps over sponsor reads. Set each category to skip, ask or ignore. Turn on DeArrow to swap clickbait titles and thumbnails for honest ones.',
    shot: 'sponsorblock',
    alt: 'UncTube settings with a SponsorBlock action for each category, and a DeArrow switch',
    tone: 'bg-white text-ink',
  },
  {
    title: ['No account?', 'No problem.'],
    body: 'Favorites and history work without signing in. Got a Google account, or three? Sign in when you feel like it.',
    shot: 'account',
    alt: 'UncTube Account tab with History, Favorites and Channels available while signed out',
    tone: 'bg-ink text-paper',
  },
]

export const STEPS = [
  { title: 'Get AltStore', body: 'It installs apps that Apple’s store won’t carry. SideStore works too.' },
  { title: 'Add the source', body: 'Tap the button on your iPhone, or paste the link into Sources.' },
  { title: 'Install UncTube', body: 'New versions show up in AltStore by themselves.' },
]

export const FAQ = [
  ['Is UncTube free?', 'Yes. It is free and open source under the GPL-3.0 license. There is nothing to buy.'],
  ['Does it really have no Shorts?', 'Shorts are filtered out of every feed. That is the whole point.'],
  ['Does it block MrBeast?', 'No, he is still there if you search for him. We just think the internet was better before every thumbnail screamed. DeArrow can calm those down.'],
  ['Why isn’t it on the App Store?', 'A YouTube app without ads or Shorts would not last there. AltStore and SideStore let you install it yourself.'],
  ['Which iPhones work?', 'Any iPhone on iOS 26 or later. There is no iPad, Mac or Android version.'],
  ['Do I need a Google account?', 'No. Watching, search, favorites and history work signed out. Signing in brings your subscriptions and playlists.'],
  ['Does it track me?', 'No. UncTube has no analytics and no crash reporting, and this page has no cookies.'],
] as const
