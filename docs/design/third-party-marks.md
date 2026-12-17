# Third-party marks in the app

The AI assistants page (`Sources/Views/Settings/AIAssistantsParts.swift`, `AssistantLogoTile`) shows a tile for
each assistant. This file records, per mark, where the file came from, what the owner's guidelines say, and what
the app shows.

**Decision, 2026-12-16 (Brian, in chat: "Swap all three now").** The tiles show each company's official mark in
place of Dormer's "CL / CH / GR" monograms. Brian added Muse as a fourth row the same day, with the file he chose, then parked it ("Drop Muse for now"): its code stays in the app but no row shows, and its file was taken out of the
app on 2026-12-16 so it does not ship (kept in `~/AgentScratch/dormer/2026-12-16/logos-raw/muse/`). Brian accepted the App Review 5.2.1 (intellectual property) risk and
the trademark risk below: none of the three companies has given written permission for this use.

Downloaded 2026-12-16. Re-check before each release: each company says it can change its terms or withdraw
permission at any time. Raw downloads: `~/AgentScratch/dormer/2026-12-16/logos-raw/`.

| Assistant | File in the app | Source URL | Download size | Guidelines |
|---|---|---|---|---|
| Claude (Anthropic) | `Assets.xcassets/AssistantLogos/claude.imageset/ClaudeIcon-Square.svg` (vector, unmodified) | https://www.anthropic.com/press-kit, which redirects to the kit https://assets.claude.com/ae59ca4ca194dac9c9dc3bc78c5829468cb0e8af.zip; file `Anthropic media resources/Anthropic logos/Claude logos/4 Claude icon/SVG/ClaudeIcon-Square.svg` | zip 26,465,941 bytes; SVG 3,048 bytes | https://www.anthropic.com/legal/trademark-guidelines |
| ChatGPT (OpenAI) | `Assets.xcassets/AssistantLogos/chatgpt.imageset/OAI_OpenAI-Blossom_Black.svg` (light) and `OAI_OpenAI-Blossom_White.svg` (dark), vector, unmodified | https://openai.com/brand/, "OpenAI logos" download https://assets.ctfassets.net/kftzwdyauwt9/1HZOG40P2AQ264b9J2jklX/c16adce3ceff2f2c98669a1c5e100dd9/OpenAI-logos.zip; files `OpenAI-logos/SVGs/OAI_OpenAI-Blossom_Black.svg` and `_White.svg` | zip 71,352 bytes; each SVG 2,415 bytes | https://openai.com/brand/ |
| Muse (parked, not in the app) | none; was `muse.imageset/muse-logo.png` (raster, 240 × 240 px, no alpha, converted from WebP to PNG with `sips`), now only in `~/AgentScratch/dormer/2026-12-16/logos-raw/muse/` | https://play-lh.googleusercontent.com/qDQUfohqN-eZh_a_YuWYlTsBPwjgrayoh2-Nf9o49kzN5Yjwk4yTyNUIFRI3o3PYks5lVAgEPrEPvFRYqxLP=w240-h480-rw (its Google Play icon), **chosen by owner 2026-12-16** ("Muse logo from facbeook") | WebP 9,208 bytes; PNG 17,728 bytes | None found; not looked for beyond the owner's link |
| Grok (xAI) | `Assets.xcassets/AssistantLogos/grok.imageset/grok-bot-logo.png` (raster, 240 × 240 px RGBA, unmodified, set as @3x = 80pt) | https://composio.dev/toolkits/grok/grok-bot-logo.png, **chosen by owner 2026-12-16** ("this is the grokbot logo") | 36,007 bytes | https://x.ai/legal/brand-guidelines (returned 403 to every fetcher; not read) |

Also downloaded and not used: the ChatGPT lockups (`ChatGPT-logos.zip`, 76,797 bytes, Blossom plus "ChatGPT"
wordmark only, too wide for a tile) and grok.com's own icons (https://grok.com/images/android-chrome-512x512.png,
8,332 bytes; https://grok.com/images/favicon.svg, 9,758 bytes). Brian chose the composio file over them.

## How each mark is shown

- **Claude:** Anthropic's square Claude icon (clay gradient, ivory spark) fills the tile. The tile only rounds its
  corners (radius 12 at 36pt, 16 at 56pt), as iOS does to an app icon. Same file in light and dark: it carries its
  own background, so it reads on both cards.
- **ChatGPT:** the Blossom file drawn at 1.3× inside the tile (`markScale`) on a
  plate of its own colour pair: black file on white in light, white file on black in dark
  (`AppColors.assistantLogoPlate`). Those are the two variants OpenAI ships; the mark is never tinted. A hairline
  edge separates the plate from a card of nearly the same colour. Why 1.3×: the file holds more margin than
  OpenAI's own clear-space figure. In "OpenAI Blossom clear space" (https://images.ctfassets.net/kftzwdyauwt9/40P4hHQOwEslhewGiU5s1l/92cb6dfaf7a5e767ca7c2e63a3ca1fb4/OAI_Public_Guidelines_020.png,
  11,323 bytes, measured 2026-12-16) the mark is 65.3% of the clear-space box; in the SVG it is 49.3% of the file.
  At 1.3× the mark is 64% of the tile (Claude's spark is 72%, with open rays) and the clear-space box is 98% of the
  tile, so only the file's surplus margin outside the box is cut. At 1× the mark read smaller and lighter than the
  other tiles (observed on the 2026-12-16 board).
- **Grok:** the composio file is a close crop: the sphere runs off its left, bottom and right edges, so filling
  the tile and rounding its corners made it read as a torn fragment (visual gate, 2026-12-16). It is now drawn
  inset at 0.78 of the tile (`AssistantKind.Logo.inset`), centred on a black plate (`AppColors.assistantLogoInkPlate`,
  black in light and dark), with its own concentric rounded corners (tile radius minus the margin, at least 4pt).
  The margin is 11% of the tile on every side (4pt in the 36pt row tile, 6pt in the 56pt sheet tile), so the tile's
  clip never touches the picture and its straight edges sit inside the plate. Owner decision 2026-12-16: "Shrink it
  inside a tile (Recommended)". The file itself is unmodified.
- **Edges:** the plates that sit on a card of nearly their own colour (the Blossom's white and black, Grok's black
  on the dark card) get a 0.5pt edge in `AppColors.assistantLogoEdge`: #5E6A96 in dark (3.1:1 on the #141C3F card,
  4.0:1 on the black plate; the old `border` was 1.4:1) and #B8C0D6 in light (1.8:1 on white).
- **Sizes:** the row tile is 36pt (it grows with Dynamic Type). The sheet header (56pt) and detail row (48pt) tiles
  grow with Dynamic Type too, capped at 80pt (`AssistantLogoTile.largeCap`): 240 px at 3x, so the Grok PNG
  (240 px) is never drawn past its pixels (inset, it is at most 62pt = 187 px).
- **Muse (parked):** no file ships. If its row comes back, `AssistantKind.muse.logo` is nil, so it shows Dormer's
  monogram until a file is added back to the asset catalog.
- No mark is recoloured, stretched (all files are square and drawn at their own aspect), cropped (except Claude's
  corners and the Blossom's surplus margin; Grok's file is drawn whole, inset), shadowed or animated. A connection none of the three owns keeps Dormer's monogram tile.

## Rules each company publishes, and where the app stands

**Anthropic** (trademark guidelines):
- Marks may be used only "as specifically permitted" and in materials Anthropic approves beforehand.
  **At risk: no approval was asked for or given.** Contact: marketing@anthropic.com.
- No changes to colour, font or proportion; keep a reasonable space around the mark; never on a background that
  hurts readability. Met: the file is unmodified, and the icon carries its own background.
- Never imply endorsement or partnership. Met: the page only says how to connect.

**OpenAI** (brand page):
- "You need separate permission from OpenAI to use OpenAI or ChatGPT logos" (plugins section), and "Use words rather
  than OpenAI logos or brand assets" to say a plugin works in ChatGPT. **At risk: the app uses the Blossom without
  that permission.** Contact: partnercomms@openai.com.
- Use the logo "only when it directly relates to OpenAI services". Met: the row connects to ChatGPT.
- The clear space is built into the file: never crop it; "always place the complete logo file". **Partly at risk:**
  the published clear-space box is kept whole, but the file's extra margin beyond it is cut by the tile (1.3×).
- No unapproved colours, textures or effects; no old Blossom; never the Blossom and wordmark together. Met: current
  Blossom file, black or white only, no wordmark.
- Never show the logo more prominently than your own brand. Met: a 36pt tile in a settings list.
- The ChatGPT product logo is the Blossom + "ChatGPT" lockup; the app shows the Blossom alone for space.
  **At risk: the brand page lets the Blossom stand alone for OpenAI, not explicitly for ChatGPT.**

**Muse:** no published brand rules were read. **At risk: the file is a store icon at 240 px, used without
permission; Brian chose it.**

**xAI** (brand page not readable: 403 to curl, WebFetch and the built-in browser):
- From search results only (not verified): refer to xAI and Grok accurately; never imply endorsement; contact
  legal@x.ai before using marks in materials. **At risk: no permission asked for, and the file comes from a third
  party (composio.dev), not from xAI.** Brian chose it knowing that.

## Changing a mark

1. Download the file from the company's own brand page when one can be read, into a new dated folder under
   `~/AgentScratch/dormer/<date>/logos-raw/`.
2. Replace the file in its image set under `Assets.xcassets/AssistantLogos/` (vector with "Preserve Vector Data"
   where offered; a raster must be at least 180 px square).
3. `AssistantKind.logo` in `AIAssistantsParts.swift` names the set and its plate. `AssistantListTests` fails if a
   listed assistant has no mark or a set does not load.
4. Update the table above with the URL, size and date.
