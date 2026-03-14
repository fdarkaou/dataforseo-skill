---
name: seo-research
description: "Research SEO opportunities via DataForSEO: keyword volume, suggestions, SERP analysis, competitors, and domain metrics."
---

# SEO Research Skill

CLI wrapper around the DataForSEO API for real keyword data: search volume, keyword difficulty, CPC, competition, SERP analysis, competitor keywords, and domain metrics.

## Setup

1. Sign up at [dataforseo.com](https://dataforseo.com)
2. Authenticate with either:
   - `DATAFORSEO_LOGIN` + `DATAFORSEO_PASSWORD`
   - `~/.config/dataforseo/credentials` as `LOGIN:PASSWORD`

## Commands

```bash
# Search volume + CPC + competition for keywords
./seo.sh volume "AI workshop België" "AI training bedrijven"

# Related keyword suggestions with difficulty scores
./seo.sh suggest "AI training"

# SERP analysis — who ranks #1-10
./seo.sh serp "AI cursus Gent"

# Competing domains for a keyword
./seo.sh competitors "AI workshop Belgium"

# Keywords a domain ranks for
./seo.sh domain-keywords "genviral.io"

# Domain overview (metrics, backlinks, traffic)
./seo.sh audit "genviral.io"
```

## Defaults

- **Country:** Belgium (2056)
- **Language:** Dutch (nl)
- Override with `--country US --lang en`

## Pricing

Pay-as-you-go, pennies per query:
- Keywords volume: $0.05 per task
- Keyword suggestions: $0.05 per task
- SERP: $0.05 per task
- Domain keywords: $0.05 per task
- Competitors: $0.05 per task
