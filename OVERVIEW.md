# Trailhead — overview

A personal Mac app for designing nature trips (hiking + wildlife) ahead of time,
so when a cheap flight shows up, the trip is already planned.

## Idea
- **Trip**: name, countries (several allowed), date window (earliest start → latest return),
  length as a day range (e.g. 12–14 days), notes, links, and sections.
- **Top icon bar**: switches pages: Trips (sidebar + editing) and Year; **+** starts a new trip.
- **Year page**: all trips on one Jan 1 → Dec 31 timeline (year ignored), sorted by start date,
  with each trip's hikes/parks listed; click a trip to open it.
- **New trip setup**: step-by-step pages: countries → dates → length → name.
- **Trip page tabs**: **Overview** and **Journey**.
- **Overview** (read only): trip name as a large title, countries with flags below it, an **Edit**
  button (opens a sheet with name, countries pop-up, season bar to drag, exact dates, trip length,
  notes, links); a full-width **When** band with the window, length and the season bar (12 months × 4,
  red season lines at 1 Mar / 1 Jun / 1 Sep / 1 Dec); hikes and parks as cards (+ Add menu); notes and
  links shown only when filled in.
- **Journey** (trip level): a vertical timeline of the whole trip: places (airport, city, town, other),
  transport between them (bus, train, ferry, taxi, car, flight: name, **From** and **To** places (OSM
  find or click the map; drawn as stop pins), duration, price, timetable, notes, links), and the trip's hikes / parks as cards (added automatically, before a final airport; "Open"
  goes to the hike). Add after the selected line; drag rows to reorder; right-click the map to add a
  place there; "Find on map" (OSM search) or click the map to position a place. The map shows places as
  pins, transport as dashed lines (its own From → To; if empty, from the line before / to the line after), hikes as green routes.
- **Section**: one hike, national park, or wildlife spot.
- **Adding a hike** (pages): basics (name, optional GPX) → getting there (town → transport → trailhead,
  each stop findable on the map through OSM) → route (from GPX, or drawn by clicking) → split into days
  (click the elevation profile or the map; "split evenly"; GPX segments become days) → one page per day
  (sleep spot, terrain, water, links) → getting back → summary.
  - Route page has three sources: **Marked trail** (search OSM marked routes by name, or click a trail
    on the map; the chosen trail lights up yellow; "Use this trail" makes it the route, "Reverse" flips
    the direction), **Draw** (click the map), or **GPX file**. Trail lines come from Waymarked Trails;
    only connected pieces of a route are used, so variants don't add straight jumps.
  - Long lines get heights from about 1,500 sampled points, filled in between.
  - GPX: track points + heights, segments, and named waypoints (types guessed from the name, editable).
  - Hand-drawn routes get heights from Open-Meteo's free elevation service when leaving the route page.
  - Heights come from Open-Meteo, one about every 100 m (max 1,000 per line), asked one request at a
    time; if its per-minute limit is hit, the app waits a minute and retries.
- Each section is a **chain** of:
  - **Stops**: where you are (region town, trailhead village, sleep spot, end point).
  - **Legs**: how you move between two stops. Transport (bus, train, ferry…) or a **hiking day**
    (distance, ascent, descent, terrain).
- **Map points** (research layer): 6 groups, one colour each; the icon shows the subcategory.
  - Sleep (green): campsite, hut / shelter, hotel / guesthouse
  - Water (blue): stream, lake, river, spring
  - Landmarks (orange): junction, mountain pass, summit, trailhead, trail finish, viewpoint
  - Only **one trailhead and one trail finish** per hike: adding or changing to a second one shows a
    warning and is refused (also checked for GPX points in the hike pages). Kept for later start/end maths.
  - Town (gray): town / village
  - Transportation (purple): bus stop, train station, ferry, airport
  - Store (brown): food store, outdoor store
- **Adding points** (hike page): right-click the map → group → subcategory. The new point is selected so
  you can name it. Drag a pin to move it; Delete removes the selected one.
- **Points panel** (right side, above the details): all points in your order, numbered 1, 2, 3…,
  with day, km from the start, and "off trail" distance. New points go to the end; **drag a row** to
  move it. **Sort along trail** puts them in walking order (points from a GPX start that way). Group chips filter the list
  and the map pins together. Right-click a row to change its type or delete it.
- **Summary** (hike page, Map / Summary switch in the header): totals for the hike, then one card per
  day with an elevation profile (landmarks marked) and a fold-away table of stretches between landmarks
  (closed by default; "Show all stretches" opens every day):
  km, metres up, metres down, walking time, km reached. Landmarks over 1 km from the trail are skipped.
  - Measured from the **trailhead** to the **trail finish** when set (and within 1 km of the route);
    route parts and points before / after them are left out, and days wholly outside are hidden.
    Without them: start to end of the route. A note explains any missing, off-route, or reversed one.
  - Walking time: DIN 33466 (4 km/h flat, 300 m/h up, 500 m/h down; larger part + half the smaller).
    Breaks not included. Pace menu: fast ×0.8, standard, heavy pack ×1.2, photo stops ×1.4, slow ×1.6.
  - Climb: heights read every 200 m along the trail, changes under 10 m ignored (coarse height data).
  - "Get heights" fills in missing heights for days drawn by hand.
  - **Build route from points**: when a hike has points but no route, the summary offers to build one.
    It follows hiking trails (BRouter, free, OSM paths + its own heights, `hiking-mountain` profile)
    through the points in list order, from the trailhead to the trail finish. Every Sleep point
    (campsite, hut, hotel) ends a day. Transport before/after is kept. "Rebuild route from points…"
    replaces the hiking days after a confirmation.
- Links (booking, timetables, permits) can be added to trips, sections, stops, legs and points.

## Map
- **Map style menu** (default OpenStreetMap): Apple Maps, OpenStreetMap, Outdoor (CyclOSM), Topographic
  (OpenTopoMap), Humanitarian, Clean (Carto Voyager). The OSM styles replace Apple's map; MapKit still runs it.
- Place search uses OpenStreetMap (Nominatim) only: Apple Maps misses small places (e.g. Theth, Albania).
  Results near what's on screen come first.
- **Trails** toggle: OpenStreetMap marked hiking routes (Waymarked Trails tiles), drawn on top.
- Trail colours (legend bottom-left of the map): red = international, blue = national,
  orange = regional, purple = local. Labels like "P08" are the route's own local number.
- **Click a trail** (with Trails on): the right panel lists the marked routes there: name, number,
  level, length, from/to, who maintains it, website, and a link to its Waymarked Trails page.
- Tiles are cached on disk (up to 1 GB) so viewed areas load fast.
- Routes: draw by clicking the map, or import a GPX file (also fills ascent/descent).

## Files
| File | What it does |
|---|---|
| `Sources/Trailhead/Models.swift` | Data: Trip, TripSection, Step (stop/leg), MapPoint, links, time window |
| `Sources/Trailhead/Store.swift` | Loads/saves all trips to `~/Library/Application Support/Trailhead/data.json` |
| `Sources/Trailhead/ContentView.swift` | Window layout, top icon bar, sidebar (trips with their sections) |
| `Sources/Trailhead/YearView.swift` | Year page: trips on a Jan–Dec timeline |
| `Sources/Trailhead/JourneyView.swift` | Trip Journey page: timeline, editors, trip map |
| `Sources/Trailhead/TripView.swift` | Trip page (name, countries, dates, length, sections, notes) and the links editor |
| `Sources/Trailhead/NewTripSetup.swift` | Step-by-step pages for creating a trip |
| `Sources/Trailhead/TripFields.swift` | Country picker and chips field, season bar, date window, day range, chip layout |
| `Sources/Trailhead/SectionView.swift` | Hike page: header (Map / Summary), map toolbar, search, right-click add |
| `Sources/Trailhead/MapCanvas.swift` | The map: OSM layers, pins, route lines, clicks |
| `Sources/Trailhead/TrailSummary.swift` | Summary maths: stretches between landmarks, climb, DIN 33466 time |
| `Sources/Trailhead/RouteFromPoints.swift` | Builds the hiking days from the numbered points via BRouter |
| `Sources/Trailhead/SummaryView.swift` | Summary screen: totals, pace, day cards, profiles |
| `Sources/Trailhead/PointsPanel.swift` | Ordered, filterable list of map points |
| `Sources/Trailhead/Inspector.swift` | Right panel: details of the selected stop, leg, point or search result |
| `Sources/Trailhead/GPX.swift` | Reads GPX files (track, heights, segments, waypoints) and elevation helpers |
| `Sources/Trailhead/HikeDraft.swift` | What the hike pages collect, day splitting, and turning it into a hike |
| `Sources/Trailhead/HikeWizard.swift` | The hike pages |
| `Sources/Trailhead/HikeWizardParts.swift` | Transport chain editor, place finder, preview map, elevation profile |
| `Sources/Trailhead/TrailLookup.swift` | Trail details on click, trail legend, trails panel |
| `Sources/Trailhead/PlaceSearch.swift` | Place search through OpenStreetMap |
| `scripts/build-app.sh` | Builds `build/Trailhead.app` (`--install` copies it to ~/Applications) |
| `scripts/make-icon.swift` | Draws the app icon |

## Build
```
./scripts/build-app.sh            # build
./scripts/build-app.sh --install  # build and install to ~/Applications
```
Command Line Tools only, no Xcode.

## Later ideas
- Export a trip for the iPhone (offline).
- "I found a flight" search: filter trips by month and length.
- Wildlife target species (link to WildTick), costs, gear lists (link to Pack Scale).

## Change log
- 2026-12-16: version 1: trips, sections, chain strip, map with OSM trails/topo, map points,
  route drawing, GPX import, Apple Maps search with "save as point".
- 2026-12-16: trips now have several countries, a date window and a day range; new trips are created
  through step-by-step setup pages.
- 2026-12-16: top icon bar (Trips / Year / New trip) and Year page.
- 2026-12-16: place search switched to OpenStreetMap only.
- 2026-12-16: trail colour legend and click-a-trail details.
- 2026-12-16: step-by-step hike pages, GPX waypoints/segments/heights, elevation profile, day splitting.
- 2026-12-16: find a marked trail inside the app (search or click), highlight it, use it as the route.
- 2026-12-17: map style menu replaces the Topo button; default is OpenStreetMap instead of Apple.
- 2026-12-17: pin bar with sticky drop mode, right-click add, draggable numbered pins, points panel with filters.
- 2026-12-17: point categories regrouped: Sleep, Water, Landmarks, Town, Transportation, Store.
- 2026-12-17: pin bar removed; points are added by right-click (group → subcategory menus).
- 2026-12-17: points keep your order; drag rows to reorder; "Sort along trail" button.
- 2026-12-17: hike Summary (distance, climb, descent, walking time between landmarks per day); climb measured every 200 m; height lookups sequential with retry.
- 2026-12-17: Trail finish category; only one trailhead and one trail finish allowed per hike.
- 2026-12-17: summary runs from trailhead to trail finish.
- 2026-12-17: build the route from numbered points (BRouter); campsites split days; fixed double-counted night stops.
- 2026-12-17: stretches table per day is collapsible (closed by default), with show/hide all.
- 2026-12-17: journey strip removed from the hike page (days come from the points; summary shows them).
  Transport legs are still stored and set in the hike pages, but can't be edited on the hike page for now.
- 2026-12-17: trip Journey page (airports, cities, transport, hikes on one timeline and map); trip page tabs.
- 2026-12-17: Overview cleaned up: countries pop-up, season bar with season lines, compact dates and length.
- 2026-12-17: Overview is read only with a big title and full-width season band; editing moved to an Edit sheet.
- 2026-12-17: transport lines get From / To places on the map.
- 2026-12-17: journey map pins numbered in journey order; no duplicate pin for a stop on an existing place.
