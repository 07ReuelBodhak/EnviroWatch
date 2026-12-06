# EnviroWatch Visual Design-System Review

Status: **REVIEW READY — AWAITING USER APPROVAL** (2026-12-06)  
Scope: Design research and audit only. Approved Stitch baseline (`377d18a0eec640c899dd2f4ec1b2775f`) and [DESIGN_TOKENS.md](file:///d:/Hackathon/EnviroWatch/docs/engineering/DESIGN_TOKENS.md) remain untouched until user approval.

---

## 1. Typography Research & Recommendation

### Candidate Comparison (`SIL Open Font License v1.1`, Google Fonts)

| Criterion | **Source Sans 3** (Recommended) | **DM Sans** | **Plus Jakarta Sans** (Current Baseline) |
|---|---|---|---|
| **Classification / Designer** | Humanist Sans-Serif (Paul D. Hunt / Adobe) | Low-contrast Geometric Sans (Colophon Foundry) | Geometric Sans (Tokotype) |
| **Static Weights & Italics** | 8 weights (`200`–`900`) + true italics + variable `wght` | 10 weights (`100`–`1000`) + true italics + variable `wght`, `opsz` | 8 weights (`200`–`800`) + true italics + variable `wght` |
| **Mobile UI & Small Label Readability (`11–14px`)** | **Best:** Open counters, clear `I`/`l`/`1` and `O`/`0` distinction, slightly narrower set width fits Indian place names, coordinates, and form helpers without awkward wrapping | **Good:** Clean geometric forms with `opsz` tuning, though rounder proportions consume slightly more horizontal width | **Fair–Good:** Wider geometric stance can crowd compact chips, badges, and helper text on 360–393dp Android screens |
| **Headings & Brand Fit** | Calm, civic, trustworthy environmental-health tone; avoids generic SaaS template feel | Friendly modern geometry; slightly neutral/editorial | Bold, expressive startup/SaaS aesthetic |
| **Warm Cream & Olive Compatibility** | Organic humanist curves pair naturally with `#fff9ef` Soft Cream & `#546b41` Deep Olive | Balanced pairing; slightly more mechanical | Clean pairing; feels slightly more commercial |
| **Offline Bundling & License** | SIL OFL 1.1; bundle `400`, `500`, `600`, `700` `.ttf` in `mobile/assets/fonts/` | SIL OFL 1.1; bundle 4 weights | SIL OFL 1.1; bundle 4 weights |

### Side-by-Side Stitch Visual Comparisons (Same Login Screen)
- **Plus Jakarta Sans** (`772b0a25bf2745cab420abbae66b80f3`): [login-register-candidate.png](file:///d:/Hackathon/EnviroWatch/.stitch/candidates/login-register-candidate.png)
- **Source Sans 3** (`bcc04a16587d4c06992227588fdaceec`): [login-source-sans-3.png](file:///d:/Hackathon/EnviroWatch/.stitch/candidates/login-source-sans-3.png)
- **DM Sans** (`0fc9a3e30a6f42809fd61dfc8bf2adde`): [login-dm-sans.png](file:///d:/Hackathon/EnviroWatch/.stitch/candidates/login-dm-sans.png)

**Recommendation:** Adopt **Source Sans 3** as the **single primary typeface** across all EnviroWatch screens (`400` Regular, `500` Medium, `600` SemiBold, `700` Bold), bundled offline in `mobile/assets/fonts/` (zero runtime font fetches).

---

## 2. Proposed Typography Scale

| Role | Size | Weight | Line Height | Letter Spacing | Usage |
|---|---:|---:|---:|---:|---|
| `display` | `32px` | `700` | `38px` | `-0.02em` | Key summary counts (tabular numerals) |
| `headline-lg` | `26px` | `700` | `32px` | `-0.02em` | Screen titles (`EnviroWatch`, `Profile Setup`) |
| `headline-md` | `20px` | `600` | `26px` | `-0.01em` | Section & sheet headers |
| `title-sm` | `16px` | `600` | `22px` | `-0.005em` | Card titles, dialog headers |
| `body-lg` | `16px` | `400` | `24px` | `0` | Primary prose, AI observation copy |
| `body-md` | `14px` | `400` | `20px` | `0` | Form inputs, list subtitles, rationale |
| `body-sm` | `12px` | `400` | `16px` | `0` | Helper text, timestamps, coordinates |
| `label-lg` | `14px` | `600` | `20px` | `0.01em` | Primary/secondary button labels |
| `label-md` | `12px` | `600` | `16px` | `0.02em` | Input field labels, segmented tabs, risk badges |
| `label-sm` | `11px` | `500` | `14px` | `0.02em` | Bottom nav labels, micro-metadata |

---

## 3. Proposed Colour System & Light/Dark Mapping

### Core, Surface, Text & Border Tokens

| Role | Light Hex | Dark Hex (from Stitch `c06bc6b1...`) | Usage |
|---|---|---|---|
| `background` / `surface` | `#FFF9EF` | `#121511` | Primary screen canvas |
| `surface-card` | `#FFFFFF` | `#1C211A` | Primary cards & input backgrounds |
| `surface-subtle` | `#FAF3E7` | `#232920` | Segmented track, secondary panels |
| `surface-elevated` | `#F4EDE1` | `#2D342A` | Nested chips, icon containers |
| `primary` (CTA fill) | `#546B41` | `#5E7848` | Primary buttons, active nav pill, focus ring |
| `on-primary` | `#FFFFFF` | `#FFFFFF` | Text/icons on primary CTA |
| `primary-accent` | `#3D532B` | `#99AD7A` | Text links, selected icons, active accents |
| `secondary-fill` | `#D5EAB2` | `#2A3325` | Subtle positive/selected badges |
| `on-secondary` | `#3B4C23` | `#D0EBB7` | Text on subtle positive badges |
| `on-surface` | `#1E1B14` | `#F2F0E6` | Primary headings & body text |
| `on-surface-muted` | `#44483F` | `#A3AD9E` | Supporting copy, form labels, nav inactive |
| `hint-text` | `#6B7065` | `#8E9889` | Placeholders (WCAG AA compliant) |
| `border-interactive` | `#74796E` | `#8E9889` | Default input borders (`>= 3:1` WCAG 1.4.11) |
| `border-subtle` | `#C4C8BB` | `#343D30` | Decorative card outlines & dividers |

### Semantic Status & Environmental-Risk Colors (Always Paired With Text + Icon)

| State / Priority | Light Badge Fill | Light Text/Icon | Dark Badge Fill | Dark Text/Icon |
|---|---|---|---|---|
| `low` / `success` | `#EFF0DD` | `#546B41` | `#232E1E` | `#99AD7A` |
| `moderate` / `warning` | `#FFF4E0` | `#8A5A00` | `#332814` | `#E8B25C` |
| `high` | `#FCECE9` | `#9E382B` | `#381E1B` | `#F29A8E` |
| `insufficient_evidence` / `info` | `#EBF2F5` | `#3B5F6E` | `#1C2B31` | `#8AB4C4` |
| `error` | `#FFDAD6` | `#BA1A1A` | `#3B1817` | `#F2B8B5` |

---

## 4. WCAG 2.2 Accessibility & Contrast Verification (Measured)

Per WCAG 2.2 Level AA (`1.4.3` >= `4.5:1` normal text, `>= 3.0:1` large text; `1.4.11` >= `3.0:1` UI component boundaries):
- **Text on Canvas/Card:** Light `#1E1B14` on `#FFF9EF` = **`16.41:1`** (Card `#FFFFFF` = **`17.18:1`**); Dark `#F2F0E6` on `#121511` = **`16.11:1`** (Card `#1C211A` = **`14.34:1`**) — **PASS**.
- **Muted Text:** Light `#44483F` on `#FFFFFF` = **`9.36:1`**; Dark `#A3AD9E` on `#1C211A` = **`7.04:1`** — **PASS**.
- **Primary CTA:** Light `#FFFFFF` on `#546B41` = **`5.90:1`**; Dark `#FFFFFF` on `#5E7848` = **`4.93:1`** — **PASS**.
- **Defects Caught & Fixed:**
  1. Light `outline-variant` (`#C4C8BB` on `#FFFFFF`) measured **`1.70:1`** (fails `1.4.11` for input borders), and Dark `#343D30` on `#1C211A` measured **`1.45:1`**. **Fix:** Use `#74796E` (**`4.47:1`**) in Light and `#8E9889` (**`5.46:1`**) in Dark for interactive input borders; reserve `#C4C8BB` / `#343D30` for decorative card dividers.
  2. Light placeholder `#74796E` on `#FFFFFF` measured **`4.47:1`** (0.03 below `4.5:1`). **Fix:** Darken `hint-text` to `#6B7065` (**>= 4.9:1**).
  3. Raw risk colors `#D99B45` (`2.41:1`), `#C45E50` (`4.15:1`), `#648A99` (`3.73:1`) fail `4.5:1` as text on `#FFFFFF`. **Fix:** Use tinted badge pairs (`#8A5A00` on `#FFF4E0` = **`5.44:1`**, `#9E382B` on `#FCECE9` = **`6.00:1`**, `#3B5F6E` on `#EBF2F5` = **`6.09:1`**).

---

## 5. Component, Interaction State & Layout System

- **Spacing Scale (8-point rhythm):** `xs=4dp`, `sm=8dp`, `md=16dp` (outer screen margin & card internal padding), `lg=24dp` (section gaps), `xl=32dp`.
- **Standardized Radii & Heights (No excessive pills everywhere):**
  - Primary/Secondary Buttons: height **`48dp`**, radius **`12dp`**.
  - Input Fields: height **`48dp`** (single-line) / min **`96dp`** (notes), radius **`12dp`**, `1dp` `#74796E` border (`2dp` `#546B41` on focus, `1.5dp` `#BA1A1A` on error).
  - Cards & Containers: radius **`16dp`**, `1dp` `#C4C8BB` border, **zero** drop shadows (use `surface-card` vs `surface` contrast; reserve subtle elevation only for bottom sheets/modals).
  - Segmented Controls (`Sign In | Create Account`): container height `44dp`, radius `12dp`, active segment radius `8dp` (not full pill).
  - Status/Risk Badges: radius **`8dp`** (compact, scannable, never oversized pills), icon `16dp` + text.
  - Icons: `Material Symbols Outlined` (`20dp` inside inputs/buttons, `24dp` app bar/nav).
  - Bottom Navigation Bar (`NavigationBar`): 4 destinations max (`Map`, `Report`, `Alerts`, `Profile`), height `64–72dp`.
- **Interaction States:**
  - *Default / Focused (`2dp` primary border) / Pressed (subtle ripple) / Selected (primary fill) / Disabled (38% opacity, exempted from contrast) / Loading (inline `18dp` spinner inside `48dp` button, inputs locked) / Error (`error` border + inline `body-sm` message below field).*
- **Responsive Android Layout:** 4-column grid with `16dp` horizontal margins (`maxWidth: 480dp` centered on tablets/foldables); `SafeArea` + `SingleChildScrollView` so keyboard never clips forms on 360dp devices.

---

## 6. Audit of Existing Stitch Candidates & Required Corrections

| Screen / Asset | Audit Findings & Inconsistencies | Required Correction |
|---|---|---|
| **Login & Registration** (`772b0a25bf2745cab420abbae66b80f3`) | Clean layout & colors; includes `Forgot Password?` link not in `TASK-006` scope; card uses slightly larger ~20px radius; `#c4c8bb` input border is `1.70:1`. | Standardize card radius to `16dp`, input border to `#74796E`, button/input heights to `48dp`; omit `Forgot Password?` link in MVP (or confirm if needed). |
| **Profile Setup & Profile** (`51a78473561b482da2a769c1ef1ccb73`) | **Drift 1:** Bottom nav includes `Rewards` tab (excluded by `D-008`). **Drift 2:** Avatar includes camera upload icon (out of `TASK-006` scope). **Drift 3:** Header has bell icon on setup screen; `Username available` is a pre-check state (backend checks uniqueness on `PUT /profile`). | Remove `Rewards` tab (`Map | Report | Alerts | Profile` only); remove avatar camera icon; keep inline `username` validation + `409` conflict message; drop bell icon on Profile Setup. |
| **Dark Mode Variant** (`c06bc6b1de4143529d3f961f74e74814`) | Preserves baseline geometry cleanly; `#343D30` border is `1.45:1` if reused on inputs. | Adopt `#121511`/`#1C211A`/`#232920` dark surfaces + `#5E7848` CTA; use `#8E9889` (`5.46:1`) for input borders. |
| **Baseline AI Analysis Results** (`377d18a0eec640c899dd2f4ec1b2775f`) | Preserved untouched; notice `#FFF8EC` vs `#FFF9EF` and `#E7E5DB` vs `#C4C8BB` minor token drift between `designMd` prose and `namedColors`. | Normalize Flutter tokens to the single canonical table in Section 3. |

---

## 7. Extension to Future MVP Screens (`TASK-007` & `TASK-008`)

- **Environmental Map (`TASK-008`):** Full-bleed `flutter_map` inside the 4-tab shell; floating search/filter chips (`8dp` radius, `#FFFFFF` / `#1C211A` with `1dp` border, no glassmorphism); bottom sheet (`20dp` top radius) for Risk-Zone details using Section 3 semantic risk badges (`low`, `moderate`, `high`, `insufficient_evidence` with icon + text) and `Source Sans 3` `body-md` rationale/limitations.
- **Camera Capture & AI Analysis (`TASK-007`):** Dedicated camera preview screen feeding directly into the preserved `AI Analysis Results & Submit` layout (`377d18a0eec640c899dd2f4ec1b2775f`), using the unified `16dp` cards, `48dp` Deep Olive CTA, `Source Sans 3`, and `body-sm` disclaimer copy.
- **Alerts Inbox & Preferences (`TASK-008`):** Clean list rows with `1dp` `#C4C8BB` / `#343D30` dividers (avoiding wrapping every notification in heavy nested cards), unread indicator dot (`#546B41` / `#99AD7A`), and `48dp` preference inputs matching Auth/Profile.
