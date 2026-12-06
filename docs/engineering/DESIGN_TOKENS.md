# Design Tokens

Status: **APPROVED LIGHT-MODE BASELINE EXTRACTED** (2026-12-06) from Stitch project `2444970936281180847` (*EnviroWatch Mobile App Design*) and baseline screen `377d18a0eec640c899dd2f4ec1b2775f` (*AI Analysis Results & Submit*).

Source files: `.stitch/source/screen-metadata.json` (`designTheme`) and `.stitch/source/ai-analysis-results-submit.html`.

> **Dark theme note:** The retrieved Stitch project (`designTheme.colorMode = LIGHT`) defines light-mode tokens only. Dark-mode color tokens are **not** guessed here; before implementing dark-theme Flutter surfaces, generate and approve a dark-mode Stitch candidate preserving component geometry and hierarchy (`design-system.md`).

## 1. Color Palette (Light Mode)

### Core & Surface Tokens (from `designTheme.namedColors` and HTML Tailwind config)
| Token | Hex | Usage |
|---|---|---|
| `primary` | `#3d532b` | Primary text/icon accent, active emphasis |
| `on-primary` | `#ffffff` | Text/icons on primary fills |
| `primary-container` | `#546b41` | Primary CTA button fill (Deep Olive) |
| `on-primary-container` | `#d0ebb6` | Content on primary container |
| `primary-fixed` | `#d0ebb7` | Fixed primary tint |
| `primary-fixed-dim` | `#b5cf9c` | Dimmed fixed primary |
| `on-primary-fixed` | `#0d2001` | High-contrast text on primary fixed |
| `on-primary-fixed-variant` | `#374d26` | Hover/variant text on primary |
| `inverse-primary` | `#b5cf9c` | Inverse primary accent |
| `secondary` | `#526438` | Secondary accent |
| `on-secondary` | `#ffffff` | Text on secondary |
| `secondary-container` | `#d5eab2` | Confidence/status badge fill (Sage tint) |
| `on-secondary-container` | `#586a3e` | Text/icons on secondary container |
| `secondary-fixed` | `#d5eab2` | Fixed secondary tint |
| `secondary-fixed-dim` | `#b9ce98` | Dimmed fixed secondary |
| `on-secondary-fixed` | `#111f00` | Text on secondary fixed |
| `on-secondary-fixed-variant` | `#3b4c23` | Variant text on secondary fixed |
| `tertiary` | `#564b33` | Tertiary accent |
| `on-tertiary` | `#ffffff` | Text on tertiary |
| `tertiary-container` | `#6f6349` | Tertiary container |
| `on-tertiary-container` | `#f1e0bf` | Text on tertiary container |
| `tertiary-fixed` | `#f1e1c0` | Fixed tertiary warm sand |
| `tertiary-fixed-dim` | `#d5c5a5` | Dimmed fixed tertiary |
| `on-tertiary-fixed` | `#231b06` | Text on tertiary fixed |
| `on-tertiary-fixed-variant` | `#50462d` | Variant text on tertiary fixed |
| `background` / `surface` / `surface-bright` | `#fff9ef` | Main Soft Cream canvas |
| `on-background` / `on-surface` | `#1e1b14` | Primary dark text |
| `on-surface-variant` | `#44483f` | Secondary/label text |
| `surface-container-lowest` | `#ffffff` | Elevated cards and inputs |
| `surface-container-low` | `#faf3e7` | Nested summary panels |
| `surface-container` | `#f4ede1` | Icon badges, subtle containers |
| `surface-container-high` | `#eee7dc` | Higher tonal surface |
| `surface-container-highest` / `surface-variant` | `#e8e2d6` | Highest tonal container / subtle card border |
| `surface-dim` | `#e0d9ce` | Dimmed surface |
| `surface-tint` | `#4e653c` | Surface tint |
| `inverse-surface` | `#333028` | Floating dark pill overlays (e.g. photo timestamp chip) |
| `inverse-on-surface` | `#f7f0e4` | Text/icons on inverse surface |
| `outline` | `#74796e` | Input placeholder / strong outline |
| `outline-variant` | `#c4c8bb` | Standard `1px` card/input border |
| `error` | `#ba1a1a` | Error state |
| `on-error` | `#ffffff` | Text on error |
| `error-container` | `#ffdad6` | Error container fill |
| `on-error-container` | `#93000a` | Text on error container |

### Semantic Risk & Status Colors (from Stitch `designMd`)
Per `FR-MAP-004` and `NFR-ACCESS-001`, risk states must always pair color with text and icon labels (never color alone):
- **Low Priority:** `#99AD7A` (Sage Green; 15% tint with `#546B41` text for badges)
- **Moderate Priority:** `#D99B45` (Amber; 15% tint for badges)
- **High Priority:** `#C45E50` (Muted Coral Red; 15% tint for badges)
- **Insufficient Evidence / Informational:** `#648A99` (Slate Blue) — visually distinct from Low Priority
- **Success:** `#547B4E` (Forest Green)

## 2. Typography

- **Font Family:** `Plus Jakarta Sans` (all roles)
- **Icon Set:** `Material Symbols Outlined` (`wght 400`, `opsz 24`; `FILL 1` for selected/verified badges)

| Role | Size | Weight | Line Height | Letter Spacing |
|---|---:|---:|---:|---:|
| `display-stat` | `36px` | `700` | `42px` | `-0.02em` |
| `headline-lg` | `28px` | `700` | `34px` | `-0.02em` |
| `headline-md` | `22px` | `600` | `28px` | `-0.01em` |
| `headline-sm` | `18px` | `600` | `24px` | `-0.01em` |
| `body-lg` | `16px` | `400` | `24px` | `0` |
| `body-md` | `14px` | `400` | `20px` | `0` |
| `body-sm` | `12px` | `400` | `16px` | `0` |
| `label-lg` | `14px` | `600` | `20px` | `0.01em` |
| `label-md` | `12px` | `600` | `16px` | `0.02em` |
| `label-sm` | `11px` | `500` | `14px` | `0.02em` |

## 3. Spacing, Layout & Shape

- **Grid:** 4-column mobile layout (`390px` baseline width), `16px` (`1rem`) outer margin and gutter, 8-point rhythm.
- **Spacing Scale:**
  - `space-xs`: `4px` (`0.25rem`)
  - `space-sm`: `8px` (`0.5rem`)
  - `space-md` / `margin` / `gutter`: `16px` (`1rem`)
  - `space-lg`: `24px` (`1.5rem`)
  - `space-xl`: `32px` (`2rem`)
- **Border Radii (`ai-analysis-results-submit.html` Tailwind config):**
  - `DEFAULT`: `4px` (`0.25rem`)
  - `lg`: `8px` (`0.5rem`) — nested containers, icon badges, timestamp pill
  - `xl`: `12px` (`0.75rem`) — cards, photo preview (`16:9`), text inputs, primary CTA button
  - `full`: `9999px` — circular icon buttons, confidence/status pills
- **Elevation:** Flat tonal surfaces (`#ffffff` on `#fff9ef`) with `1px` solid `outline-variant` (`#c4c8bb`) borders; avoid heavy drop shadows on standard cards.
