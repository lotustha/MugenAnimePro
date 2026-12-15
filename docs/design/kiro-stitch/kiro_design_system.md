---
name: "Kiro"
description: "Calm, cinematic, dark-first streaming design system for Kiro — built for young anime fans in India and Nepal on mid-range Android devices."
---

## Overview

Kiro is a calm, cinematic, dark-mode streaming experience for anime in Sub, Dub, and Hindi, alongside manga, anime news, and wallpapers. Designed for young anime fans in India and Nepal on mid-range Android phones, the interface stays quiet and uncluttered so anime artwork remains the hero.

The visual language relies on deep charcoal surfaces (`#1D1D1F`), crisp 1px hairlines, off-white (`#F5F5F7`) primary actions, and a single electric blue accent (`#007AFF`) reserved strictly for the rising-sun brand mark, playback progress bars, and active navigation markers.

### Do's and Don'ts

- **Do** keep artwork as the hero with generous negative space and 16px page margins.
- **Do** use solid off-white (`#F5F5F7`) with dark text (`#1D1D1F`) for primary buttons and translucent off-white for secondary actions.
- **Don't** use gradient text, neon glows, glassmorphism (`backdrop-blur`), or heavy drop shadows.
- **Don't** use `#007AFF` decoratively on cards or large fills; reserve it for the logo, progress bars, unread dots, and selected tab markers.

## Colors

The palette is built on a deep charcoal ground (`#1D1D1F`) with two stepped tonal surfaces for cards (`#262629`) and bottom sheets (`#303034`), separated by subtle `1px` hairlines (`#3A3A3E`). Text hierarchy moves from crisp off-white (`#F5F5F7`) to muted neutral (`#AAAAAA`) and quiet hints (`#8E8E93`).

```yaml
colors:
  background: "#1D1D1F"
  surface: "#1D1D1F"
  on-surface: "#F5F5F7"
  surface-card: "#262629"
  on-surface-card: "#F5F5F7"
  surface-sheet: "#303034"
  on-surface-sheet: "#F5F5F7"
  outline: "#3A3A3E"
  secondary-text: "#AAAAAA"
  hint-text: "#8E8E93"
  primary: "#F5F5F7"
  on-primary: "#1D1D1F"
  accent: "#007AFF"
  on-accent: "#161616"
  gold: "#FFC107"
```

## Typography

Headings and screen titles use **Poppins** SemiBold (`600`) for clean geometric structure. All body copy, metadata, form labels, and controls use **Mulish** for effortless legibility on mid-range mobile screens. Every text style uses solid color only—never gradient text.

```yaml
typography:
  display-lg:
    fontFamily: "Poppins"
    fontSize: 36px
    fontWeight: 600
    lineHeight: 44px
    letterSpacing: -0.5px
  display-lg-mobile:
    fontFamily: "Poppins"
    fontSize: 28px
    fontWeight: 600
    lineHeight: 36px
    letterSpacing: -0.3px
  headline-lg:
    fontFamily: "Poppins"
    fontSize: 24px
    fontWeight: 600
    lineHeight: 32px
    letterSpacing: -0.2px
  headline-md:
    fontFamily: "Poppins"
    fontSize: 20px
    fontWeight: 600
    lineHeight: 28px
    letterSpacing: -0.1px
  title-md:
    fontFamily: "Poppins"
    fontSize: 16px
    fontWeight: 600
    lineHeight: 22px
    letterSpacing: 0px
  body-lg:
    fontFamily: "Mulish"
    fontSize: 16px
    fontWeight: 400
    lineHeight: 24px
    letterSpacing: 0px
  body-md:
    fontFamily: "Mulish"
    fontSize: 14px
    fontWeight: 400
    lineHeight: 20px
    letterSpacing: 0px
  body-sm:
    fontFamily: "Mulish"
    fontSize: 12px
    fontWeight: 400
    lineHeight: 16px
    letterSpacing: 0.1px
  label-lg:
    fontFamily: "Mulish"
    fontSize: 15px
    fontWeight: 600
    lineHeight: 20px
    letterSpacing: 0px
  label-md:
    fontFamily: "Mulish"
    fontSize: 13px
    fontWeight: 600
    lineHeight: 18px
    letterSpacing: 0.1px
  label-sm:
    fontFamily: "Mulish"
    fontSize: 11px
    fontWeight: 600
    lineHeight: 14px
    letterSpacing: 0.2px
```

## Layout & Spacing

Designed for Android mobile (`390 x 844`) using a fluid single-column layout with `16px` horizontal page margins and generous vertical breathing room. Consistent `4px` and `8px` spacing steps keep controls, inputs, and card rows cleanly aligned.

```yaml
spacing:
  gutter-xs: 4px
  gutter-sm: 8px
  gutter-md: 16px
  gutter-lg: 24px
  gutter-xl: 32px
  section: 32px
  page-margin: 16px
```

## Elevation & Depth

Hierarchy is expressed through tonal surface steps (`#0A0A0A` ground, `#161616` cards, `#1F1F1F` sheets) and `1px` hairlines (`#2A2A2A`), never heavy shadows or frosted glass blurs. Overlays over full-bleed key art use clean black linear fades so white and off-white typography remains effortless to read.

## Shapes

Poster art uses a tight `6px` radius so edges feel sharp and cinematic, while cards and input containers use a `12px` radius. Pills and primary/secondary action buttons use `9999px` or `12px` depending on context.

```yaml
rounded:
  poster: 6px
  DEFAULT: 8px
  card: 12px
  lg: 16px
  full: 9999px
```

## Motion & Micro-interaction

Motion is understated, fast, and GPU-friendly for smooth 60fps performance on mid-range Android devices. Only `transform`, `opacity`, and `color` animate.

```yaml
motion:
  state-change:
    duration: 120ms
    delay: 0ms
    timingFunction: ease-out
  surface-enter:
    duration: 240ms
    delay: 0ms
    timingFunction: cubic-bezier(0.2, 0, 0, 1)
  surface-exit:
    duration: 160ms
    delay: 0ms
    timingFunction: cubic-bezier(0.3, 0, 1, 1)
```

## Voice & Content Strategy

- **Tone:** Calm, direct, and welcoming—never loud, pushy, or filled with gamer clichés.
- **Capitalisation:** Sentence case across all headings, buttons, tabs, and labels ("Welcome back", "Get started", "Create an account").
- **Action Labels:** Short, clear verb phrases ("Sign in", "Create account", "Continue with Google", "Next", "Get started").
- **States:** Plain, honest copy with a single clear next step.

## Components

Component implementations live as individual HTML sticker sheet files in
`components/`. Each file contains the canonical, styled HTML components with
`<!-- COMPONENT: name -->` comment markers. Read each file before use.

- **Button** → `@components/button.html` — `button-primary`, `button-icon`, `button-with-icon`
- **Input Field** → `@components/input-field.html` — `input-field-text`, `input-field-icon`
- **Typography** → `@components/typography.html` — `typography-display`, `typography-body`, `typography-label`
