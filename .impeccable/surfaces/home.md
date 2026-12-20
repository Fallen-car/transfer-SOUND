# Home surface brief

## Scope

Sound Modem home, shared send/receive/chat entry points, and the first send and
receive setup flows. Native adaptive Flutter UI for Android, Windows, and Linux.

## Primary target

`lib/screens/home_screen.dart`

## Mode

Operate.

## Audience and job

Someone beside another device needs to start a short offline acoustic transfer
without reading help or configuring a protocol first.

## Success

The user can choose Send or Receive immediately, then progress into a clear
setup flow; Chat remains equally discoverable. All transfer claims remain
honest until a real acoustic backend is implemented.

## Constraints

- The supplied SRS is the source of truth; no network, GPT API, analytics,
  encryption, or iOS/macOS support.
- Preserve Material 3 interaction and navigation conventions on Android while
  adapting structure for desktop widths.
- Large touch targets, accessible labels, scalable text, keyboard navigation,
  and reduced motion.
- Do not imply that acoustic transfer, notifications, or history are already
  operational before their milestones are implemented.

## Direction contract

### THESIS

Start a sound-only transfer in one glance: two clear actions—SEND and RECEIVE—
lead the hierarchy, while TEXT CHAT remains a first-class third path. Refuse a
generic dashboard of abstract metrics as the landing page.

### OWN-WORLD

Use the SRS's dark charcoal terminal base, phosphor-green primary action, and
amber/blue/paper alternate themes. Distinguish panels with measured borders,
status LEDs, segmented progress, and a monospaced face only for live
measurements; keep long-form instructions in a readable sans face. Avoid
decorative glow and visual noise.

### STORY

The user sees that the app transfers data by sound, chooses Send or Receive,
and is told clearly when a workflow is only a not-yet-connected preview. A
compact link-status area conveys that the acoustic backend is not yet active;
it must never simulate successful delivery.

### FIRST VIEWPORT

On phones, place the product name and local-only indicator first, followed by
two equal-weight, full-width SEND and RECEIVE actions and a clearly visible
TEXT CHAT action. Keep history and settings reachable without competing with
the main task. On expanded windows, place a Material navigation rail beside a
centered, width-limited action area and a concise connection/status panel; do
not stretch phone controls across the whole screen.

### FORM

seed: none (pinned), "Clean Old-School" (SRS section 3.1) and the explicit
"SEND, RECEIVE, TEXT CHAT" home structure (SRS section 3.2).

### FINISH

unreviewed and undocumented is unfinished; this build ends with the finish review, the verdict, DESIGN.md, and every shipping raster carrying its provenance
