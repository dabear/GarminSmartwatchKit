# GarminSmartwatchKit — experimental

> **Experimental.** Not tested on a Garmin yet. Don't rely on it for treatment decisions.

Garmin (Connect IQ) as a LoopKit `SmartwatchManager` plugin, for hosts such as [Trio](https://github.com/nightscout/Trio) and Loop.

It is derived from Trio's `GarminManager`, `GarminWatchState` and `GarminWatchSettings` (Trio contributors, MIT). The Connect IQ code is Trio's. What changed is where the data comes from: the plugin builds the Garmin watch state only from what it reads from its host (`SmartwatchManagerDelegate`) after `hostDataDidChange`, and keeps its devices and settings in its own `rawState`.

## What it does

- Sends glucose (with 2 h of history for SwissAlpine, the complication app and LoopGraph, readings at least 5 minutes apart whatever the CGM, 24 entries at most), trend, delta, IOB, COB, last loop, temp or scheduled basal, ISF, eventual glucose, sensitivity ratio and target to:
  - a watchface: Trio, SwissAlpine, or none;
  - one watch app, next to the watchface or instead of it: Trio Complication, or none;
  - one datafield: Trio, SwissAlpine, [LoopGraph](https://github.com/elnjensen/LoopGraphDatafield) (Eric Jensen; not in the Connect IQ store, built and installed by the user), or none.
- Each watch app gets only the parts it reads (LoopGraph: the forecast cone), and history only if it shows it.
- **Display only:** it declares `glucose`, `history`, `loopStatus` and `therapy`, and no remote actions. Nothing goes from the watch to the host.
- Settings: watches (chosen in Garmin Connect), watchface, datafield, watch app, display values, glucose colours and time in range. Trio Complication saved as the watchface by an earlier version becomes the watch app, with no watchface.
- Logs go to the host's device log.

## Using it

- **Frameworks:** `GarminSmartwatchKit` and `GarminSmartwatchKitUI`, for hosts that link plugins (Trio).
- **Plugin bundle:** `GarminSmartwatchPlugin.loopplugin`, for hosts that load plugin bundles (Loop). Loop's Garmin and personal builds load it and offer it in Add Watch like any watch.
- **Dependencies:** LoopKit and LoopKitUI (the `next-dev` API, as Loop and Trio since #1718 use) from the host's workspace, and Garmin's [Connect IQ SDK](https://github.com/garmin/connectiq-companion-app-sdk-ios) (Swift package).
- **Host app:** needs a URL scheme (Garmin Connect calls back with the chosen watches; the host passes that URL to `hostDidReceiveURL`) and `LSApplicationQueriesSchemes` for Garmin Connect (`gcm-ciq`), as Trio and Loop's Garmin and personal branches have.

The project is generated with [XcodeGen](https://github.com/yonaskolb/XcodeGen) from `project.yml`; the generated project is committed.

## Screenshot

Until 2026-11-09 Loop's personal build listed Garmin as coming soon, as below; it now offers Garmin like any watch:

<img src="docs/loop-add-watch-coming-soon.png" width="220" alt="Loop's Add Watch: Pebble, and Garmin marked Coming soon">

## Licence

MIT. See `LICENSE`, which keeps Trio's copyright notice.
