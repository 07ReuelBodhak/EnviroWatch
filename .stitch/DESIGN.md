# EnviroWatch Stitch Design

Status: RETRIEVED (2026-12-06) via `stitch` MCP (`get_project`, `list_screens`, `get_screen`, `download_file`).

- Project ID: `2444970936281180847`
- Project title: `EnviroWatch Mobile App Design`
- Approved Baseline Screen ID: `377d18a0eec640c899dd2f4ec1b2775f`
- Approved Baseline Screen Title: `AI Analysis Results & Submit` (`780x1816` screenshot / `390x906` design instance, `MOBILE`)

## Retrieved Local Baseline Files

- `.stitch/source/ai-analysis-results-submit.html`
- `.stitch/source/ai-analysis-results-submit.png`
- `.stitch/source/screen-metadata.json`

## Project Screen Inventory (`2444970936281180847`)

| Screen ID | Title | MVP Scope |
|---|---|---|
| `8a23140ddfe24043a464bbadd950a6a3` | EnviroWatch Primary Logo | Included (asset) |
| `94a62ea4b12445d88e490e71f1206c4c` | Splash Screen | Included |
| `012bb4198d2243739a34b00862cd4cd5` | Onboarding 1 - Your Environment Matters | Included |
| `b25eca210b214f44a093079b88f5c5eb` | Onboarding 2 - Understand Your Surroundings | Included |
| `bab05f8e15de470ba29245174362a4c3` | Onboarding 3 - Every Contribution Counts | Included |
| `c835f1275d344b39b8462553e2db9257` | Sign Up Screen | Included |
| `91b3f6b5b7494e90960ff2494c884cd9` | Location Permission Intro | Included |
| `7ebc5f9cfcea42d596b32a6ad1528a40` | Home Screen | Included |
| `88960cd789bf46209e67bed1026b02ea` | Report Environmental Issue | Included |
| `53fe60058a7c4f5394d2da67f15353ad` | AI Analysis Progress | Included |
| `377d18a0eec640c899dd2f4ec1b2775f` | AI Analysis Results & Submit | Included (Baseline) |
| `f8016d29e1624d7cbadbcd20c2202f9e` | Report Confirmation | Included |
| `d45901c09f2f41698b2f61158b052477` | Incident Details | Included |
| `1f33bdd839ee4d6190d4549e0430ce8e` | Hotspot Intelligence | Included |
| `d9a0fbd7fdc747bc86daba90a2c37c98` | Interactive Environmental Map | Included |
| `24439f8004c64970aa68cc17ee17c497` | Rewards & Community Contribution | **OUT_OF_SCOPE_MVP** (Decision D-008; do not delete in Stitch, do not implement) |
| `32b8be354a2b4ebebbb911622bacc3fd` | Notification Centre | Included |
| `010ed13345d34d5a9874c41d7d77df73` | Profile & Settings | Included |

## Change workflow

Treat the retrieved screen as an immutable approved baseline. Store new requests as separate Stitch candidates/variants, and preserve prompt, source screen ID, generated metadata, screenshot, HTML, and assets. Ask the user to approve a candidate before implementing it in Flutter. Update the approved design tokens only after the corresponding design change is approved.
