# LimeLight

Turn-by-turn scooter navigation for iPhone. Built because Google Maps kept failing mid-ride.

Shows nearby Lime scooters on the map, tap one to navigate, get spoken directions + haptic feedback the whole way. No API keys, no subscriptions, no backend — just you and Apple Maps.

## Features

- Live Lime scooter map — pulls real-time availability from Lime's public GBFS feed
- Tap any scooter to navigate to it or open it in the Lime app
- Turn-by-turn directions with spoken guidance and haptic cues
- Auto-rerouting if you go off course
- Speed display, ETA, remaining distance
- Recent destinations saved locally
- Dark mode, always-on screen during navigation
- Works in SF, LA, NYC, Seattle, Chicago, Miami, DC, Austin, Denver, Portland, Boston, San Diego

## How it works

Zero external API cost:
- **Maps & routing** — Apple Maps via `MKDirections`
- **Scooter data** — Lime's public [GBFS](https://github.com/MobilityData/gbfs) feed (no auth required)
- **Directions audio** — `AVSpeechSynthesizer` (on-device)

## Building

Requirements: Xcode 15+, iOS 17 target, a free Apple Developer account.

1. Clone the repo
2. Open `ScooterNav.xcodeproj`
3. In Signing & Capabilities, set your Team to your Apple ID
4. Select your iPhone as the destination and hit Run

No third-party dependencies.

## Adding cities

Edit the `cityTable` in `ScooterFeed.swift` — add a Lime GBFS city slug and its center coordinates. Lime's full city list is at `https://data.lime.bike/api/partners/v2/gbfs/`.

## License

MIT
