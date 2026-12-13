# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.0.0] - 2026-12-10

### Added

- Minimalist iOS 27.0 utility to log numbers and maintain running sums in under three seconds, opening directly to the last active counter with a custom numeric keypad, live preview, Date & Note pills, optional target progress bar, and 4-second Undo toast.
- Multiple counters with custom units (prefix/suffix), decimal precision (`0`, `1`, `2`, `Auto`), negative-total guard, reset cadences (`Never`, `Daily`, `Weekly`, `Monthly`), a WCAG-accessible accent palette, and up to 3 quick presets.
- History & ledger: period-grouped ledger with closing sums, running totals per row, inline editing, swipe-to-delete with Undo, and dynamic recalculation.
- Widgets & Control Center controls: Small, Medium Single, Medium 2×2, Lock Screen (Circular & Rectangular), and Control Center controls.
- Shortcuts, Siri & Action Button via `Add to Total`, `Get Total`, `Open Total`, and `Get History` AppIntents.
- Local-first SwiftData with private CloudKit sync: exact base-10 `Decimal` math, additive soft-delete sync, and CSV/JSON export.
