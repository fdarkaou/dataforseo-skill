# DataForSEO Skill

A lightweight public repo for the `seo-research` agent skill: one `SKILL.md` plus a Bash CLI wrapper around the DataForSEO API.

It covers the high-value SEO workflows you actually need in practice:

- Search volume, CPC, and competition
- Keyword suggestions, related terms, and difficulty
- SERP inspection and search intent
- Competitor keywords, traffic, and keyword gaps
- Relevant pages and backlink/referring-domain analysis
- On-page audit kickoff and status checks
- LLM mention tracking

## Repo Layout

```text
.
├── README.md
├── SKILL.md
├── seo.sh
└── scripts/
    └── seo.sh
```

`seo.sh` at the repo root is a small launcher. The real implementation lives in `scripts/seo.sh`.

## Requirements

- `bash`
- `curl`
- `jq`
- A DataForSEO account

## OS Support

- macOS
- Linux
- WSL

Windows without Bash is not supported directly.

## Auth

Use either environment variables:

```bash
cp .env.example .env
export DATAFORSEO_LOGIN="your-login"
export DATAFORSEO_PASSWORD="your-password"
```

Or store `LOGIN:PASSWORD` in:

```bash
~/.config/dataforseo/credentials
```

You can override the credentials file path with:

```bash
export DATAFORSEO_CREDENTIALS_FILE="/path/to/credentials"
```

## Defaults

- Country: Belgium (`2056`)
- Language: Dutch (`nl`)

Override per command:

```bash
./seo.sh volume "AI workshop Belgium" --country 2840 --lang en
```

Or via environment variables:

```bash
export DATAFORSEO_COUNTRY_CODE=2840
export DATAFORSEO_LANG_CODE=en
```

## Examples

```bash
# Volume + CPC + competition
./seo.sh volume "AI workshop Belgium" "AI training companies"

# Related ideas
./seo.sh suggest "AI training"
./seo.sh related "nextjs boilerplate" --lang en --country 2840
./seo.sh keyword-suggest "social media scheduler" --lang en --country 2840

# SERP + intent
./seo.sh serp "AI course Ghent"
./seo.sh intent "buy nextjs template" "how to build saas" --lang en --country 2840

# Competitive research
./seo.sh competitors "AI workshop Belgium"
./seo.sh domain-keywords "genviral.io" --lang en --country 2840
./seo.sh keyword-gap example.com competitor.com --lang en --country 2840
./seo.sh traffic example.com competitor.com --lang en --country 2840

# Backlinks + pages
./seo.sh backlink-gap competitor-a.com competitor-b.com --not example.com
./seo.sh referring "example.com"
./seo.sh relevant-pages "example.com" --lang en --country 2840

# Technical SEO
./seo.sh onpage "example.com" --pages 50
./seo.sh onpage-status "<task-id>"

# AI visibility
./seo.sh llm-mentions "example.com"
```

## Commands

```text
volume
suggest
serp
competitors
domain-keywords
audit
related
keyword-suggest
difficulty
intent
keyword-gap
backlink-gap
relevant-pages
traffic
referring
onpage
onpage-status
llm-mentions
```

## Using It As A Skill

This repo keeps the original `SKILL.md` so it can be dropped into an agent skills directory as-is.

If your agent runtime supports filesystem-based skills, place this repo under your skills folder and keep the structure intact.

## Notes

- The script does not make real API calls during setup; it only hits DataForSEO when you run a command.
- Some endpoints are pay-per-use, so check your DataForSEO pricing before running large batches.

## Verification

```bash
bash -n seo.sh scripts/seo.sh
./seo.sh --help
```
