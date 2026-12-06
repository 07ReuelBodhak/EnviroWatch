# Design Tokens

Status: **APPROVED FOR `TASK-006`+** (2026-12-06) — Reconciled from Stitch baseline `377d18a0eec640c899dd2f4ec1b2775f`, Stitch Dark Mode variant `c06bc6b1de4143529d3f961f74e74814`, and [DESIGN_SYSTEM_REVIEW.md](file:///d:/Hackathon/EnviroWatch/docs/engineering/DESIGN_SYSTEM_REVIEW.md).

## 1. Typography

- **Primary Font Family (Single Typeface):** `Source Sans 3` (SIL OFL 1.1), bundled offline in `mobile/assets/fonts/` (`400` Regular, `500` Medium, `600` SemiBold, `700` Bold).
- **Icon Set:** `Material Symbols Outlined` (`20dp` inputs/buttons, `24dp` app bars/navigation).

| Role | Size | Weight | Line Height | Letter Spacing |
|---|---:|---:|---:|---:|
| `display` | `32px` | `700` | `38px` | `-0.02em` |
| `headline-lg` | `26px` | `700` | `32px` | `-0.02em` |
| `headline-md` | `20px` | `600` | `26px` | `-0.01em` |
| `title-sm` | `16px` | `600` | `22px` | `-0.005em` |
| `body-lg` | `16px` | `400` | `24px` | `0` |
| `body-md` | `14px` | `400` | `20px` | `0` |
| `body-sm` | `12px` | `400` | `16px` | `0` |
| `label-lg` | `14px` | `600` | `20px` | `0.01em` |
| `label-md` | `12px` | `600` | `16px` | `0.02em` |
| `label-sm` | `11px` | `500` | `14px` | `0.02em` |

## 2. Color Palette (Light & Dark Modes)

| Token | Light Hex | Dark Hex | Usage |
|---|---|---|---|
| `background` / `surface` | `#FFF9EF` | `#121511` | Primary screen canvas |
| `surface-card` | `#FFFFFF` | `#1C211A` | Primary cards & input backgrounds |
| `surface-subtle` | `#FAF3E7` | `#232920` | Segmented track & secondary panels |
| `surface-elevated` | `#F4EDE1` | `#2D342A` | Nested chips & icon containers |
| `primary` | `#546B41` | `#5E7848` | Primary CTA fill, active nav pill, focus ring |
| `on-primary` | `#FFFFFF` | `#FFFFFF` | Text/icons on primary CTA |
| `primary-accent` | `#3D532B` | `#99AD7A` | Text links & active accents |
| `secondary-fill` | `#D5EAB2` | `#2A3325` | Subtle positive/selected badges |
| `on-secondary` | `#3B4C23` | `#D0EBB7` | Text on subtle positive badges |
| `on-surface` | `#1E1B14` | `#F2F0E6` | Primary headings & body text |
| `on-surface-muted` | `#44483F` | `#A3AD9E` | Supporting copy, form labels, nav inactive |
| `hint-text` | `#6B7065` | `#8E9889` | Placeholders (`>= 4.5:1` WCAG AA) |
| `border-interactive` | `#74796E` | `#8E9889` | Interactive input borders (`>= 3:1` WCAG 1.4.11) |
| `border-subtle` | `#C4C8BB` | `#343D30` | Decorative card outlines & dividers |

### Semantic Status & Environmental-Risk Colors (Always Paired With Text + Icon)

| State / Priority | Light Fill | Light Text/Icon | Dark Fill | Dark Text/Icon |
|---|---|---|---|---|
| `low` / `success` | `#EFF0DD` | `#546B41` | `#232E1E` | `#99AD7A` |
| `moderate` / `warning` | `#FFF4E0` | `#8A5A00` | `#332814` | `#E8B25C` |
| `high` | `#FCECE9` | `#9E382B` | `#381E1B` | `#F29A8E` |
| `insufficient_evidence` / `info` | `#EBF2F5` | `#3B5F6E` | `#1C2B31` | `#8AB4C4` |
| `error` | `#FFDAD6` | `#BA1A1A` | `#3B1817` | `#F2B8B5` |

## 3. Spacing, Layout & Component Geometry

- **Spacing Scale:** `xs = 4dp`, `sm = 8dp`, `md = 16dp` (outer margins & card padding), `lg = 24dp`, `xl = 32dp`.
- **Buttons & Inputs:** Height `48dp`, radius `12dp` (`1dp` `border-interactive`, `2dp` `primary` on focus, `1.5dp` `error` on error).
- **Cards:** Radius `16dp`, `1dp` `border-subtle`, zero drop shadow.
- **Segmented Controls:** Height `44dp`, container radius `12dp`, active segment radius `8dp`.
- **Badges:** Radius `8dp`, `16dp` icon + text.
- **Navigation Bar:** 5 destinations (`Map`, `Report`, `Cleanups`, `Alerts`, `Profile`), no `Rewards` tab (`D-008`, `D-014`).
