# Third-party marks in the app

The AI assistants page (`Sources/Views/Settings/AIAssistantsParts.swift`, `AssistantLogoTile`) shows a tile for
each assistant. This file records, per mark, where an official asset comes from, what the owner's guidelines allow,
and what the app shows today.

Checked 2026-12-16. Re-check before adding any mark: each company says it can change its terms or withdraw
permission at any time.

| Assistant | Official asset | Guidelines | Use in a "connect to" row | App shows |
|---|---|---|---|---|
| Claude (Anthropic) | No public logo kit. Anthropic supplies images on request. | https://www.anthropic.com/legal/trademark-guidelines (PDF: https://assets.claude.com/f7874b435aabdaee5f836e888b4439b9b56a934b.pdf) | Needs prior approval: marks only "as specifically permitted by us and only in materials we approve beforehand". Contact: marketing@anthropic.com | Monogram "Cl" |
| ChatGPT (OpenAI) | No download kit. The brand page only shows example images. | https://openai.com/brand/ | For integrations, OpenAI says "Use words rather than OpenAI logos or brand assets". Logos need separate permission. Contact: partnercomms@openai.com | Monogram "Ch" |
| Grok (xAI) | No public logo kit found. | https://x.ai/legal/brand-guidelines (returned 403 to the fetcher. These terms come from search results, not from reading the page) | Marks only to refer to xAI accurately. Contact legal@x.ai before use in materials | Monogram "Gr" |

## Rules that apply once a company grants permission

- **Anthropic:** no changes to colour, font or proportion. Keep "a reasonable space" around the mark. Never place it on a background that hurts readability. Use the sizes and spacing that come with the supplied files.
- **OpenAI:** clear space is built into each logo file, so never crop it. Never recolour it or add effects. Never show the logo more prominently than Dormer's own brand. Never combine the Blossom and the wordmark. Never use the old Blossom.
- **xAI:** refer to xAI and Grok accurately. Never imply an endorsement.

## How to add a mark later

1. Get written permission and the supplied files from the company.
2. Put the vector (or PNG ≥ 512 px) in `Assets.xcassets` as `assistant_<id>`, with a dark variant if the guidelines give one.
3. Make `AssistantLogoTile` show the image in place of the monogram, keeping the clear space.
4. Record the permission, source URL and date in the table above.
