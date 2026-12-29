---
status: accepted
date: 2026-12-22
deciders: fork maintainer
---
# 0010. iPhone-only fork: AVPlayer is the default player, TOS is a per-video fallback

## Context and problem statement

This fork becomes an iPhone-only app (iOS 26+) for watching videos. It drops iPadOS, macOS, tvOS
and Shorts. It must support background audio, Picture-in-Picture and quality that follows the
network (Wi-Fi vs cellular). The TOS player (ADR-0006) can do none of the three: WKWebView PiP has
no user activation (ADR-0007), TOS audio does not survive backgrounding, and YouTube's player owns
quality.

## Decision

- AVPlayer plays every video. `PlayerRouter` opens the TOS embed only for a video whose
  stream sources are all exhausted. That video gets no PiP or background audio.
- This supersedes ADR-0006. ADR-0007 still holds: there is no live handoff between engines.
  ADR-0008 is moot because Shorts are removed.
- New stream resolution goes into `StreamSource` adapters (ADR-0005), with client settings
  fetched as remote config. No new branches go into `PlaybackViewModel+Fallback.swift`.
- Plan: `docs/superpowers/plans/2026-12-22-iphone-classic-fork.md`.

## Consequences
- Good: native PiP, background audio, lock-screen controls, and a cellular quality cap.
- Bad: stream extraction breaks whenever YouTube changes clients, so remote config and the
  TOS fallback are the mitigations. Extraction and background play break YouTube's terms, so
  expect sideloading or TestFlight only.
- Bad: upstream changes no longer merge cleanly. Port fixes by hand.

## Manual Xcode checklist (`project.pbxproj` is hook-protected)
Done on 2026-12-27.

1. Delete targets `Smart Tube`, `SmartTubeTVUITests`, `SafariExtension` and
   `SmartTubeDownloadWidget`.
2. `SmartTube`: `SUPPORTED_PLATFORMS = iphoneos iphonesimulator`, `TARGETED_DEVICE_FAMILY = 1`,
   `IPHONEOS_DEPLOYMENT_TARGET = 26.0`. Remove `Info-macOS.plist`, the macOS entitlements and the
   iPad orientation keys.
3. `SmartTubeShareExtension` and `SmartTubeUITests`: family 1, iOS 26, no `macosx`.
4. Remove references to UI-test files that later phases delete.

## Alternatives considered
- Keep TOS as the default: rejected, because it cannot meet the PiP, background and quality
  requirements.
- AVPlayer only, with no embed fallback: rejected, because videos would fail outright when
  extraction breaks.
