import type { ComponentChildren } from 'preact'

const INK = '#101010'
const RED = '#e0001b'
const ACID = '#ffe600'
const CREAM = '#fff3e2'
const HAIR = '#2e1812'
const MOUSTACHE =
  'M0 -38 C-45 -85 -125 -70 -165 -15 C-190 20 -225 25 -255 5 C-240 75 -165 105 -95 85 C-50 72 -15 45 0 20 C15 45 50 72 95 85 C165 105 240 75 255 5 C225 25 190 20 165 -15 C125 -70 45 -85 0 -38Z'

function Art({ box, children }: { box: string; children: ComponentChildren }) {
  return (
    <svg viewBox={box} class="block h-auto w-full overflow-visible" aria-hidden="true">
      {children}
    </svg>
  )
}

const text = { fontFamily: 'Archivo Variable, Arial, sans-serif', fontWeight: 900 }
const ink = { stroke: INK, 'stroke-width': 6, 'stroke-linejoin': 'round', 'stroke-linecap': 'round' } as const

/** Unc's face, about 200 x 220 with its centre near 0,0. The moustache is the one in the app icon. */
function Unc({ mood }: { mood: 'smug' | 'sad' }) {
  return (
    <g>
      <path d="M-78 -92 Q-78 -122 -50 -108 L104 -18 Q126 0 104 18 L-50 108 Q-78 122 -78 92Z" fill={CREAM} {...ink} stroke-width={8} />
      {mood === 'smug' ? (
        <path d="M-56 -14 A14 14 0 0 0 -28 -14Z M22 -14 A14 14 0 0 0 50 -14Z" fill={INK} {...ink} />
      ) : (
        [-42, 32].map((x) => (
          <g key={x}>
            <ellipse cx={x} cy="-16" rx="12" ry="15" fill={INK} stroke={INK} stroke-width="5" />
            <circle cx={x + 4} cy="-21" r="4.5" fill="#fff" />
          </g>
        ))
      )}
      <path
        d={mood === 'smug' ? 'M-62 -34 Q-42 -44 -22 -34 M16 -44 Q32 -58 48 -44' : 'M-64 -36 L-26 -52 M54 -36 L16 -52'}
        fill="none"
        stroke={HAIR}
        stroke-width="11"
        stroke-linecap="round"
      />
      <path transform="translate(-5 36) scale(.42)" d={MOUSTACHE} fill={HAIR} />
      {mood === 'sad' && <path d="M56 0 q-14 26 0 31 q14 -5 0 -31Z" fill="#53b7ff" {...ink} stroke-width={4} />}
    </g>
  )
}

/** A cartoon glove seen from the front: three curled fingers, the thumb folded across them. */
export function FingerUnc() {
  const arm = 'M290 330 C340 450 512 460 520 330'
  return (
    <Art box="0 0 640 470">
      <path d={arm} fill="none" stroke={INK} stroke-width="44" stroke-linecap="round" />
      <path d={arm} fill="none" stroke={CREAM} stroke-width="26" stroke-linecap="round" />
      <g transform="translate(200 230) scale(1.62)">
        <Unc mood="smug" />
      </g>
      <g transform="translate(414 18)" fill="#fff" {...ink} stroke-width={9}>
        <path d="M16 150 H206 V226 C206 268 176 290 146 292 H72 C38 288 16 262 16 226Z" />
        {/* Open at the bottom, so no line cuts the finger off from the hand. */}
        <path d="M71 214 V26 A26 26 0 0 1 123 26 V214" />
        <rect x="17" y="98" width="54" height="112" rx="26" />
        <rect x="123" y="98" width="46" height="100" rx="23" />
        <rect x="167" y="114" width="40" height="82" rx="20" />
        <path d="M22 256 C-2 230 6 200 38 196 L118 184 C150 182 154 224 124 230 L88 238" />
        <rect x="54" y="280" width="106" height="38" rx="15" fill={RED} />
      </g>
      <g fill="none" stroke={ACID} stroke-width="10" stroke-linecap="round">
        <path d="M456 34 L426 12 M450 78 L414 72 M568 34 L598 12 M574 78 L610 72" />
      </g>
    </Art>
  )
}

export function SadUnc() {
  return (
    <Art box="0 0 260 280">
      <g transform="translate(118 122)">
        <Unc mood="sad" />
      </g>
      <g transform="rotate(-4 130 246)">
        <rect x="6" y="220" width="248" height="52" fill={INK} />
        <text x="130" y="256" text-anchor="middle" font-size="23" style={text} fill="#fff">
          LEAVE UNC ALONE
        </text>
      </g>
    </Art>
  )
}

const STAR = 'M0 -24 L7 -8 L24 -7 L11 4 L15 21 L0 12 L-15 21 L-11 4 L-24 -7 L-7 -8Z'

export function FiveStars() {
  return (
    <Art box="0 0 310 112">
      <rect x="4" y="4" width="302" height="104" rx="14" fill="#fff" {...ink} />
      {[0, 1, 2, 3, 4].map((i) => (
        <path key={i} transform={`translate(${47 + i * 54} 44)`} d={STAR} fill={RED} />
      ))}
      <text x="155" y="94" text-anchor="middle" font-size="19" style={{ ...text, fontWeight: 700 }} fill={INK}>
        when stars meant something
      </text>
    </Art>
  )
}

export function Buffering() {
  return (
    <Art box="0 0 220 220">
      <rect x="4" y="4" width="212" height="212" rx="20" fill={INK} />
      <g class="spin" style={{ transformOrigin: '110px 92px' }}>
        {Array.from({ length: 8 }, (_, i) => (
          <circle key={i} cx="110" cy="50" r="10" fill="#fff" opacity={0.15 + i * 0.12} transform={`rotate(${i * 45} 110 92)`} />
        ))}
      </g>
      <text x="110" y="182" text-anchor="middle" font-size="22" style={{ ...text, fontWeight: 700 }} fill="#fff">
        buffering… 3%
      </text>
    </Art>
  )
}

export function P240() {
  return (
    <Art box="0 0 220 130">
      <rect x="4" y="4" width="212" height="122" rx="14" fill={RED} {...ink} />
      <text x="110" y="76" text-anchor="middle" font-size="68" style={text} fill="#fff">
        240p
      </text>
      <text x="110" y="107" text-anchor="middle" font-size="19" style={{ ...text, fontWeight: 700 }} fill="#fff">
        and we liked it
      </text>
    </Art>
  )
}

export function First() {
  return (
    <Art box="0 0 270 170">
      <path d="M20 6 H250 Q264 6 264 20 V108 Q264 122 250 122 H108 L62 162 L70 122 H20 Q6 122 6 108 V20 Q6 6 20 6Z" fill={ACID} {...ink} />
      <text x="135" y="86" text-anchor="middle" font-size="68" style={text} fill={INK}>
        FIRST!
      </text>
    </Art>
  )
}

export function Construction() {
  return (
    <Art box="0 0 290 150">
      <clipPath id="cone">
        <rect x="4" y="4" width="282" height="142" rx="8" />
      </clipPath>
      <rect x="4" y="4" width="282" height="142" rx="8" fill={ACID} />
      <g clip-path="url(#cone)" stroke={INK} stroke-width="16">
        {Array.from({ length: 12 }, (_, i) => (
          <path key={i} d={`M${i * 34 - 40} 32 l34 -34 M${i * 34 - 40} 152 l34 -34`} />
        ))}
      </g>
      <rect x="4" y="4" width="282" height="142" rx="8" fill="none" {...ink} />
      <rect x="4" y="30" width="282" height="90" fill={ACID} stroke={INK} stroke-width="5" />
      <text x="145" y="68" text-anchor="middle" font-size="31" style={text} fill={INK}>
        THIS PAGE IS
      </text>
      <text x="145" y="103" text-anchor="middle" font-size="31" style={text} fill={INK}>
        FINISHED
      </text>
    </Art>
  )
}

export function VisitorCounter() {
  return (
    <Art box="0 0 300 110">
      <rect x="4" y="4" width="292" height="102" fill="#c9c9c9" stroke={INK} stroke-width="5" />
      <text x="150" y="32" text-anchor="middle" font-size="18" style={{ ...text, fontWeight: 700 }} fill={INK}>
        you are visitor number
      </text>
      {[...'0002011'].map((digit, i) => (
        <g key={i}>
          <rect x={18 + i * 38} y="44" width="36" height="50" fill={INK} />
          <text x={36 + i * 38} y="82" text-anchor="middle" font-size="38" font-family="ui-monospace, Menlo, monospace" font-weight="700" fill="#4dff5c">
            {digit}
          </text>
        </g>
      ))}
    </Art>
  )
}

export function NoShorts() {
  return (
    <Art box="0 0 220 220">
      <circle cx="110" cy="110" r="96" fill="#fff" />
      <rect x="76" y="42" width="68" height="126" rx="14" fill={INK} />
      <path d="M98 82 L130 104 L98 126Z" fill="#fff" />
      <path d="M42 42 L178 178" stroke={RED} stroke-width="22" />
      <circle cx="110" cy="110" r="96" fill="none" stroke={RED} stroke-width="22" />
    </Art>
  )
}

/** Name only on purpose: no photo or likeness. */
export function DearMrBeast() {
  return (
    <Art box="0 0 300 190">
      <path d="M8 14 L292 4 L296 178 L14 186Z" fill="#fff" {...ink} />
      <rect x="26" y="26" width="248" height="42" fill={RED} transform="rotate(-2 150 47)" />
      <text x="150" y="57" text-anchor="middle" font-size="29" style={text} fill="#fff" transform="rotate(-2 150 47)">
        HELLO, I’M NOT
      </text>
      <text x="152" y="130" text-anchor="middle" font-size="52" style={text} fill={INK} transform="rotate(-2 150 120)">
        MrBeast
      </text>
      <text x="154" y="164" text-anchor="middle" font-size="19" style={{ ...text, fontWeight: 700 }} fill={INK} transform="rotate(-2 150 160)">
        nobody is getting $10,000
      </text>
    </Art>
  )
}
