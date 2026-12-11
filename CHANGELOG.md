# Changelog

## 0.2.0 — 2026-12-11

- The card is now a panel built like Omarchy's own: 380 wide, a hero with
  refresh and console buttons, label/value pairs, section headers with
  counts, and rows with a keyboard cursor. Rows open Runpod's console.
- The bar shows the icon alone, as the built-in widgets do, with the hourly
  spend beside it only while pods run. The label holds still while the panel
  is open, so the panel doesn't jump.
- Running pods are a filled dot, stopped ones hollow, failed ones red.
- Keys: arrows, Enter, r, o, Esc, Tab; IPC open/close/toggle.

## 0.1.0 — 2026-12-11

- First release: balance or hourly spend on the bar, a card with pods and
  serverless endpoints, low-balance and failed-pod warnings. Read-only,
  through runpodctl.
