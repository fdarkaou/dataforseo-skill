#!/usr/bin/env bash
set -euo pipefail

# SEO Research CLI — DataForSEO API wrapper
# Auth:
#   - DATAFORSEO_LOGIN + DATAFORSEO_PASSWORD
#   - or ~/.config/dataforseo/credentials (LOGIN:PASSWORD)

CREDS_FILE="${DATAFORSEO_CREDENTIALS_FILE:-${HOME}/.config/dataforseo/credentials}"
BASE="${DATAFORSEO_API_BASE:-https://api.dataforseo.com/v3}"

# Defaults: Belgium, Dutch
COUNTRY_CODE="${DATAFORSEO_COUNTRY_CODE:-2056}"
LANG_CODE="${DATAFORSEO_LANG_CODE:-nl}"

require_bin() {
  command -v "$1" >/dev/null 2>&1 || {
    echo "ERROR: Missing required dependency: $1" >&2
    exit 1
  }
}

usage() {
  local exit_code="${1:-1}"

  cat <<EOF
Usage: seo.sh <command> [options] <args>

Commands (original):
  volume    <keyword> [keyword...]   Search volume, CPC, competition
  suggest   <seed_keyword>           Related keywords with difficulty
  serp      <keyword>                SERP analysis (who ranks #1-10)
  competitors <keyword>              Competing domains
  domain-keywords <domain>           Keywords a domain ranks for
  audit     <domain>                 Domain overview metrics

Commands (extended):
  related         <keyword>                    "Searches related to" keywords (PASF replacement)
  keyword-suggest <keyword>                    Labs keyword suggestions (better than Google Ads)
  difficulty      <keyword> [keyword...]       Bulk keyword difficulty (0-100)
  intent          <keyword> [keyword...]       Search intent classification
  keyword-gap     <domain1> <domain2>          Keywords domain1 ranks for but domain2 doesn't
  backlink-gap    <domain1> [domain2...] --not <your_domain>  Referring domains linking to competitors but not you
  relevant-pages  <domain>                     Top pages by traffic & keyword count
  traffic         <domain> [domain...]         Bulk traffic estimation for domains
  referring       <domain>                     Referring domains with backlink counts
  onpage          <domain> [--pages N]         Technical SEO audit (crawl + 50 checks)
  onpage-status   <task_id>                    Check on-page audit progress
  llm-mentions    <domain>                     AI/LLM brand mention tracking

Options:
  --country <code>    Location code (default: 2056 = Belgium)
  --lang <code>       Language code (default: nl)
  --limit <n>         Max results (default: 50)
  --json              Raw JSON output
  --not <domain>      Exclude domain (used with backlink-gap)
  --pages <n>         Max pages to crawl (used with onpage, default: 100)

Examples:
  seo.sh volume "AI workshop België"
  seo.sh suggest "AI training" --lang en --country 2840
  seo.sh related "nextjs boilerplate" --lang en --country 2840
  seo.sh difficulty "ai wrapper" "saas starter kit" --lang en --country 2840
  seo.sh intent "buy nextjs template" "how to build saas" --lang en --country 2840
  seo.sh keyword-gap example.com competitor.com --lang en --country 2840
  seo.sh backlink-gap competitor-a.com competitor-b.com --not example.com
  seo.sh relevant-pages example.com --lang en --country 2840
  seo.sh traffic example.com competitor.com --lang en --country 2840
  seo.sh onpage example.com --pages 50
  seo.sh llm-mentions example.com

Auth:
  export DATAFORSEO_LOGIN="your-login"
  export DATAFORSEO_PASSWORD="your-password"

  # or store LOGIN:PASSWORD in:
  #   ~/.config/dataforseo/credentials
EOF
  exit "$exit_code"
}

date_from_default() {
  if date -u -d '3 months ago' +%Y-%m-01 >/dev/null 2>&1; then
    date -u -d '3 months ago' +%Y-%m-01
  elif date -u -v-3m +%Y-%m-01 >/dev/null 2>&1; then
    date -u -v-3m +%Y-%m-01
  else
    date -u +%Y-%m-01
  fi
}

load_auth() {
  local creds=""

  if [[ -n "${DATAFORSEO_LOGIN:-}" || -n "${DATAFORSEO_PASSWORD:-}" ]]; then
    if [[ -z "${DATAFORSEO_LOGIN:-}" || -z "${DATAFORSEO_PASSWORD:-}" ]]; then
      echo "ERROR: Set both DATAFORSEO_LOGIN and DATAFORSEO_PASSWORD." >&2
      exit 1
    fi
    creds="${DATAFORSEO_LOGIN}:${DATAFORSEO_PASSWORD}"
  elif [[ -f "$CREDS_FILE" ]]; then
    creds=$(tr -d '\n' < "$CREDS_FILE")
  else
    echo "ERROR: Missing DataForSEO credentials." >&2
    echo "Set DATAFORSEO_LOGIN and DATAFORSEO_PASSWORD, or create ${CREDS_FILE} with LOGIN:PASSWORD." >&2
    exit 1
  fi

  AUTH=$(printf '%s' "$creds" | base64 | tr -d '\n')
}

api_get() {
  local endpoint="$1"
  curl -sS -X GET "${BASE}${endpoint}" \
    -H "Authorization: Basic ${AUTH}"
}

api() {
  local endpoint="$1"
  local payload="$2"
  curl -sS -X POST "${BASE}${endpoint}" \
    -H "Authorization: Basic ${AUTH}" \
    -H "Content-Type: application/json" \
    -d "$payload"
}

# --- Parse global options ---
COMMAND=""
ARGS=()
LIMIT=50
RAW_JSON=false
EXCLUDE_DOMAIN=""
MAX_PAGES=100

while [[ $# -gt 0 ]]; do
  case "$1" in
    --country) COUNTRY_CODE="$2"; shift 2 ;;
    --lang) LANG_CODE="$2"; shift 2 ;;
    --limit) LIMIT="$2"; shift 2 ;;
    --json) RAW_JSON=true; shift ;;
    --not) EXCLUDE_DOMAIN="$2"; shift 2 ;;
    --pages) MAX_PAGES="$2"; shift 2 ;;
    -h|--help) usage 0 ;;
    *)
      if [[ -z "$COMMAND" ]]; then
        COMMAND="$1"
      else
        ARGS+=("$1")
      fi
      shift
      ;;
  esac
done

[[ -z "$COMMAND" ]] && usage 1
[[ ${#ARGS[@]} -eq 0 ]] && { echo "ERROR: Missing argument"; usage 1; }

require_bin curl
require_bin jq
require_bin base64
load_auth

# --- Helper: format output ---
fmt() {
  if $RAW_JSON; then
    cat
  else
    jq -r "$1" 2>/dev/null || cat
  fi
}

check_status() {
  local response="$1"
  local status_code
  status_code=$(echo "$response" | jq -r '.status_code // empty' 2>/dev/null)
  if [[ "$status_code" != "20000" && "$status_code" != "" ]]; then
    local msg
    msg=$(echo "$response" | jq -r '.status_message // "Unknown error"' 2>/dev/null)
    echo "API Error ($status_code): $msg" >&2
    if $RAW_JSON; then echo "$response"; fi
    exit 1
  fi
}

# --- Commands ---

cmd_volume() {
  # Build keywords array
  local kw_json="["
  for kw in "${ARGS[@]}"; do
    kw_json+="\"$kw\","
  done
  kw_json="${kw_json%,}]"

  local payload
  payload=$(cat <<EOJSON
[{
  "keywords": ${kw_json},
  "location_code": ${COUNTRY_CODE},
  "language_code": "${LANG_CODE}",
  "date_from": "$(date_from_default)"
}]
EOJSON
)

  local response
  response=$(api "/keywords_data/google_ads/search_volume/live" "$payload")
  check_status "$response"

  if $RAW_JSON; then
    echo "$response"
  else
    echo "$response" | jq -r '
      .tasks[]?.result[]? |
      "Keyword: \(.keyword)
  Volume: \(.search_volume // "N/A")
  CPC: $\(.cpc // 0 | tostring)
  Competition: \(.competition // "N/A") (\(.competition_index // "N/A"))
  Trend: \((.monthly_searches // [] | map(.search_volume) | map(tostring) | join(" → ")) // "N/A")
---"'
  fi
}

cmd_suggest() {
  local seed="${ARGS[0]}"
  local payload
  payload=$(cat <<EOJSON
[{
  "keyword": "${seed}",
  "location_code": ${COUNTRY_CODE},
  "language_code": "${LANG_CODE}",
  "include_seed_keyword": true,
  "limit": ${LIMIT}
}]
EOJSON
)

  local response
  response=$(api "/keywords_data/google_ads/keywords_for_keywords/live" "$payload")
  check_status "$response"

  if $RAW_JSON; then
    echo "$response"
  else
    echo "Suggestions for: ${seed}"
    echo "========================"
    echo "$response" | jq -r '
      .tasks[]?.result[]? |
      "\(.keyword)\t Vol: \(.search_volume // 0)\t CPC: $\(.cpc // 0)\t Comp: \(.competition // "N/A")"' | \
      sort -t$'\t' -k2 -rn | head -n "$LIMIT"
  fi
}

cmd_serp() {
  local keyword="${ARGS[0]}"
  local payload
  payload=$(cat <<EOJSON
[{
  "keyword": "${keyword}",
  "location_code": ${COUNTRY_CODE},
  "language_code": "${LANG_CODE}",
  "device": "desktop",
  "os": "windows"
}]
EOJSON
)

  local response
  response=$(api "/serp/google/organic/live/regular" "$payload")
  check_status "$response"

  if $RAW_JSON; then
    echo "$response"
  else
    echo "SERP for: ${keyword}"
    echo "========================"
    echo "$response" | jq -r '
      .tasks[]?.result[]?.items[]? |
      select(.type == "organic") |
      "#\(.rank_absolute) \(.domain)
  \(.title)
  \(.url)
---"' | head -60
  fi
}

cmd_competitors() {
  local keyword="${ARGS[0]}"
  local payload
  payload=$(cat <<EOJSON
[{
  "keywords": ["${keyword}"],
  "location_code": ${COUNTRY_CODE},
  "language_code": "${LANG_CODE}",
  "limit": ${LIMIT}
}]
EOJSON
)

  local response
  response=$(api "/dataforseo_labs/google/competitors_domain/live" "$payload")
  check_status "$response"

  if $RAW_JSON; then
    echo "$response"
  else
    echo "Competitors for: ${keyword}"
    echo "========================"
    echo "$response" | jq -r '
      .tasks[]?.result[]?.items[]? |
      "\(.domain)\t Relevance: \(.avg_position // "N/A")\t Keywords: \(.se_keywords // 0)\t Traffic: \(.estimated_paid_traffic_cost // 0)"' | head -n "$LIMIT"
  fi
}

cmd_domain_keywords() {
  local domain="${ARGS[0]}"
  local payload
  payload=$(cat <<EOJSON
[{
  "target": "${domain}",
  "location_code": ${COUNTRY_CODE},
  "language_code": "${LANG_CODE}",
  "limit": ${LIMIT},
  "order_by": ["keyword_data.keyword_info.search_volume,desc"]
}]
EOJSON
)

  local response
  response=$(api "/dataforseo_labs/google/ranked_keywords/live" "$payload")
  check_status "$response"

  if $RAW_JSON; then
    echo "$response"
  else
    echo "Keywords for: ${domain}"
    echo "========================"
    echo "$response" | jq -r '
      .tasks[]?.result[]?.items[]? |
      "Pos #\(.ranked_serp_element.serp_item.rank_absolute // "?") — \(.keyword_data.keyword)
  Volume: \(.keyword_data.keyword_info.search_volume // 0) | CPC: $\(.keyword_data.keyword_info.cpc // 0)
---"' | head -n $((LIMIT * 3))
  fi
}

cmd_audit() {
  local domain="${ARGS[0]}"

  # Domain metrics
  local payload
  payload=$(cat <<EOJSON
[{
  "target": "${domain}",
  "location_code": ${COUNTRY_CODE},
  "language_code": "${LANG_CODE}"
}]
EOJSON
)

  echo "Domain Audit: ${domain}"
  echo "========================"

  # Ranked keywords summary
  local kw_response
  kw_response=$(api "/dataforseo_labs/google/ranked_keywords/live" "$payload")

  if $RAW_JSON; then
    echo "$kw_response"
  else
    local total_kw
    total_kw=$(echo "$kw_response" | jq -r '.tasks[]?.result[]?.total_count // 0')
    echo "Total ranked keywords: ${total_kw}"

    echo ""
    echo "Top keywords by volume:"
    echo "$kw_response" | jq -r '
      .tasks[]?.result[]?.items[:10][]? |
      "  #\(.ranked_serp_element.serp_item.rank_absolute // "?") \(.keyword_data.keyword) (vol: \(.keyword_data.keyword_info.search_volume // 0))"'
  fi

  # Domain overview via backlinks
  echo ""
  echo "Backlink profile:"
  local bl_payload
  bl_payload=$(cat <<EOJSON
[{
  "target": "${domain}",
  "internal_list_limit": 0,
  "backlinks_status_type": "live"
}]
EOJSON
)

  local bl_response
  bl_response=$(api "/backlinks/summary/live" "$bl_payload")

  if $RAW_JSON; then
    echo "$bl_response"
  else
    echo "$bl_response" | jq -r '
      .tasks[]?.result[]? |
      "  Backlinks: \(.external_links_count // 0)
  Referring domains: \(.referring_domains // 0)
  Rank: \(.rank // "N/A")
  Domain rank: \(.domain_from_rank // "N/A")"'
  fi
}

# --- Extended Commands ---

cmd_related() {
  local seed="${ARGS[0]}"
  local payload
  payload=$(cat <<EOJSON
[{
  "keyword": "${seed}",
  "location_code": ${COUNTRY_CODE},
  "language_code": "${LANG_CODE}",
  "limit": ${LIMIT}
}]
EOJSON
)

  local response
  response=$(api "/dataforseo_labs/google/related_keywords/live" "$payload")
  check_status "$response"

  if $RAW_JSON; then
    echo "$response"
  else
    echo "Related keywords for: ${seed}"
    echo "========================"
    echo "$response" | jq -r '
      .tasks[]?.result[]?.items[]? |
      "\(.keyword_data.keyword)\t Vol: \(.keyword_data.keyword_info.search_volume // 0)\t CPC: $\(.keyword_data.keyword_info.cpc // 0)\t Comp: \(.keyword_data.keyword_info.competition // "N/A")"' | \
      sort -t$'\t' -k2 -rn | head -n "$LIMIT"
  fi
}

cmd_keyword_suggest() {
  local seed="${ARGS[0]}"
  local payload
  payload=$(cat <<EOJSON
[{
  "keyword": "${seed}",
  "location_code": ${COUNTRY_CODE},
  "language_code": "${LANG_CODE}",
  "limit": ${LIMIT}
}]
EOJSON
)

  local response
  response=$(api "/dataforseo_labs/google/keyword_suggestions/live" "$payload")
  check_status "$response"

  if $RAW_JSON; then
    echo "$response"
  else
    echo "Keyword suggestions for: ${seed}"
    echo "========================"
    echo "$response" | jq -r '
      .tasks[]?.result[]?.items[]? |
      "\(.keyword)\t Vol: \(.keyword_info.search_volume // 0)\t CPC: $\(.keyword_info.cpc // 0)\t Diff: \(.keyword_properties.keyword_difficulty // "N/A")\t Intent: \(.search_intent_info.main_intent // "N/A")"' | \
      sort -t$'\t' -k2 -rn | head -n "$LIMIT"
  fi
}

cmd_difficulty() {
  local kw_json="["
  for kw in "${ARGS[@]}"; do
    kw_json+="\"$kw\","
  done
  kw_json="${kw_json%,}]"

  local payload
  payload=$(cat <<EOJSON
[{
  "keywords": ${kw_json},
  "location_code": ${COUNTRY_CODE},
  "language_code": "${LANG_CODE}"
}]
EOJSON
)

  local response
  response=$(api "/dataforseo_labs/google/bulk_keyword_difficulty/live" "$payload")
  check_status "$response"

  if $RAW_JSON; then
    echo "$response"
  else
    echo "Keyword Difficulty"
    echo "========================"
    echo "$response" | jq -r '
      .tasks[]?.result[]?.items[]? |
      "\(.keyword)\t Difficulty: \(.keyword_difficulty // "N/A")/100"' | \
      sort -t$'\t' -k2 -n
  fi
}

cmd_intent() {
  local kw_json="["
  for kw in "${ARGS[@]}"; do
    kw_json+="\"$kw\","
  done
  kw_json="${kw_json%,}]"

  local payload
  payload=$(cat <<EOJSON
[{
  "keywords": ${kw_json},
  "location_code": ${COUNTRY_CODE},
  "language_code": "${LANG_CODE}"
}]
EOJSON
)

  local response
  response=$(api "/dataforseo_labs/google/search_intent/live" "$payload")
  check_status "$response"

  if $RAW_JSON; then
    echo "$response"
  else
    echo "Search Intent"
    echo "========================"
    echo "$response" | jq -r '
      .tasks[]?.result[]?.items[]? |
      "\(.keyword)\t Intent: \(.keyword_intent.label // "N/A") (\(.keyword_intent.probability // 0 | . * 100 | floor)%)\t Secondary: \((.secondary_keyword_intents // [] | map(.label) | join(", ")) // "none")"'
  fi
}

cmd_keyword_gap() {
  [[ ${#ARGS[@]} -lt 2 ]] && { echo "ERROR: Need 2 domains. Usage: seo.sh keyword-gap <domain1> <domain2>"; exit 1; }
  local domain1="${ARGS[0]}"
  local domain2="${ARGS[1]}"

  local payload
  payload=$(cat <<EOJSON
[{
  "target1": "${domain1}",
  "target2": "${domain2}",
  "intersections": false,
  "location_code": ${COUNTRY_CODE},
  "language_code": "${LANG_CODE}",
  "limit": ${LIMIT},
  "order_by": ["keyword_data.keyword_info.search_volume,desc"]
}]
EOJSON
)

  local response
  response=$(api "/dataforseo_labs/google/domain_intersection/live" "$payload")
  check_status "$response"

  if $RAW_JSON; then
    echo "$response"
  else
    local total
    total=$(echo "$response" | jq -r '.tasks[]?.result[]?.total_count // 0')
    echo "Keyword Gap: ${domain1} ranks, ${domain2} doesn't"
    echo "Total gaps found: ${total}"
    echo "========================"
    echo "$response" | jq -r '
      .tasks[]?.result[]?.items[]? |
      "\(.keyword_data.keyword)\t Vol: \(.keyword_data.keyword_info.search_volume // 0)\t CPC: $\(.keyword_data.keyword_info.cpc // 0)\t Intent: \(.keyword_data.search_intent_info.main_intent // "N/A")"' | \
      head -n "$LIMIT"
  fi
}

cmd_backlink_gap() {
  # Build targets object from ARGS
  local targets="{"
  local i=1
  for domain in "${ARGS[@]}"; do
    targets+="\"$i\": \"$domain\","
    i=$((i + 1))
  done
  targets="${targets%,}}"

  local exclude=""
  if [[ -n "$EXCLUDE_DOMAIN" ]]; then
    exclude=", \"exclude_targets\": [\"${EXCLUDE_DOMAIN}\"]"
  fi

  local payload
  payload=$(cat <<EOJSON
[{
  "targets": ${targets}${exclude},
  "limit": ${LIMIT},
  "order_by": ["rank,desc"]
}]
EOJSON
)

  local response
  response=$(api "/backlinks/domain_intersection/live" "$payload")
  check_status "$response"

  if $RAW_JSON; then
    echo "$response"
  else
    local total
    total=$(echo "$response" | jq -r '.tasks[]?.result[]?.total_count // 0')
    echo "Backlink Gap: domains linking to ${ARGS[*]} but not ${EXCLUDE_DOMAIN:-"(no exclusion)"}"
    echo "Total referring domains found: ${total}"
    echo "========================"
    echo "$response" | jq -r '
      .tasks[]?.result[]?.items[]? |
      "Domain: \(.domain // "N/A")
  Backlinks: \(.backlinks // 0) | Rank: \(.rank // "N/A")
---"' | head -n $((LIMIT * 3))
  fi
}

cmd_relevant_pages() {
  local domain="${ARGS[0]}"
  local payload
  payload=$(cat <<EOJSON
[{
  "target": "${domain}",
  "location_code": ${COUNTRY_CODE},
  "language_code": "${LANG_CODE}",
  "limit": ${LIMIT},
  "order_by": ["metrics.organic.etv,desc"]
}]
EOJSON
)

  local response
  response=$(api "/dataforseo_labs/google/relevant_pages/live" "$payload")
  check_status "$response"

  if $RAW_JSON; then
    echo "$response"
  else
    echo "Top pages for: ${domain}"
    echo "========================"
    echo "$response" | jq -r '
      .tasks[]?.result[]?.items[]? |
      "Page: \(.page_address)
  Keywords: \(.metrics.organic.count // 0) | Traffic (ETV): \(.metrics.organic.etv // 0 | floor) | Paid: $\(.metrics.organic.estimated_paid_traffic_cost // 0 | floor)
---"' | head -n $((LIMIT * 3))
  fi
}

cmd_traffic() {
  local targets_json="["
  for domain in "${ARGS[@]}"; do
    targets_json+="\"$domain\","
  done
  targets_json="${targets_json%,}]"

  local payload
  payload=$(cat <<EOJSON
[{
  "targets": ${targets_json},
  "location_code": ${COUNTRY_CODE},
  "language_code": "${LANG_CODE}"
}]
EOJSON
)

  local response
  response=$(api "/dataforseo_labs/google/bulk_traffic_estimation/live" "$payload")
  check_status "$response"

  if $RAW_JSON; then
    echo "$response"
  else
    echo "Traffic Estimation"
    echo "========================"
    echo "$response" | jq -r '
      .tasks[]?.result[]?.items[]? |
      "\(.target)
  Organic: \(.metrics.organic.etv // 0 | floor) ETV | \(.metrics.organic.count // 0) keywords
  Paid: \(.metrics.paid.etv // 0 | floor) ETV | \(.metrics.paid.count // 0) keywords
---"'
  fi
}

cmd_referring() {
  local domain="${ARGS[0]}"
  local payload
  payload=$(cat <<EOJSON
[{
  "target": "${domain}",
  "limit": ${LIMIT},
  "order_by": ["backlinks,desc"]
}]
EOJSON
)

  local response
  response=$(api "/backlinks/referring_domains/live" "$payload")
  check_status "$response"

  if $RAW_JSON; then
    echo "$response"
  else
    echo "Referring domains for: ${domain}"
    echo "========================"
    echo "$response" | jq -r '
      .tasks[]?.result[]?.items[]? |
      "\(.domain)\t Backlinks: \(.backlinks // 0)\t Rank: \(.rank // "N/A")\t First seen: \(.first_seen // "N/A")"' | \
      head -n "$LIMIT"
  fi
}

cmd_onpage() {
  local domain="${ARGS[0]}"
  local payload
  payload=$(cat <<EOJSON
[{
  "target": "${domain}",
  "max_crawl_pages": ${MAX_PAGES}
}]
EOJSON
)

  local response
  response=$(api "/on_page/task_post" "$payload")
  check_status "$response"

  local task_id
  task_id=$(echo "$response" | jq -r '.tasks[]?.id // empty')

  if $RAW_JSON; then
    echo "$response"
  else
    echo "OnPage audit started for: ${domain}"
    echo "Task ID: ${task_id}"
    echo "Max pages: ${MAX_PAGES}"
    echo ""
    echo "Check progress with: seo.sh onpage-status ${task_id}"
  fi
}

cmd_onpage_status() {
  local task_id="${ARGS[0]}"

  local response
  response=$(api_get "/on_page/summary/${task_id}")

  if $RAW_JSON; then
    echo "$response"
  else
    local progress pages score
    progress=$(echo "$response" | jq -r '.tasks[]?.result[]?.crawl_progress // "unknown"')
    pages=$(echo "$response" | jq -r '.tasks[]?.result[]?.crawl_status?.pages_crawled // 0')
    score=$(echo "$response" | jq -r '.tasks[]?.result[]?.page_metrics?.onpage_score // "pending"')

    echo "OnPage Audit Status"
    echo "========================"
    echo "Progress: ${progress}"
    echo "Pages crawled: ${pages}"
    echo "Score: ${score}/100"

    if [[ "$progress" == "finished" ]]; then
      echo ""
      echo "Issues found:"
      echo "$response" | jq -r '
        .tasks[]?.result[]?.page_metrics?.checks // {} |
        to_entries |
        map(select(.value > 0 and (.key | test("^(is_https|seo_friendly|has_html|canonical)") | not))) |
        sort_by(-.value) |
        .[] |
        "  \(.key): \(.value) pages"'
    fi
  fi
}

cmd_llm_mentions() {
  local domain="${ARGS[0]}"
  local payload
  payload=$(cat <<EOJSON
[{
  "target": "${domain}",
  "limit": ${LIMIT}
}]
EOJSON
)

  local response
  response=$(api "/ai_optimization/llm_mentions/search/live" "$payload")
  check_status "$response"

  if $RAW_JSON; then
    echo "$response"
  else
    local count
    count=$(echo "$response" | jq -r '.tasks[]?.result_count // 0')
    echo "LLM Mentions for: ${domain}"
    echo "Total mentions: ${count}"
    echo "========================"
    if [[ "$count" -gt 0 ]]; then
      echo "$response" | jq -r '
        .tasks[]?.result[]?.items[]? |
        "Query: \(.keyword // "N/A")
  LLM: \(.se_type // "N/A") | Position: \(.position // "N/A")
  Snippet: \(.snippet // "N/A" | .[0:200])
---"' | head -n $((LIMIT * 4))
    else
      echo "No LLM mentions found yet."
    fi
  fi
}

# --- Dispatch ---
case "$COMMAND" in
  volume)           cmd_volume ;;
  suggest)          cmd_suggest ;;
  serp)             cmd_serp ;;
  competitors)      cmd_competitors ;;
  domain-keywords)  cmd_domain_keywords ;;
  audit)            cmd_audit ;;
  related)          cmd_related ;;
  keyword-suggest)  cmd_keyword_suggest ;;
  difficulty)       cmd_difficulty ;;
  intent)           cmd_intent ;;
  keyword-gap)      cmd_keyword_gap ;;
  backlink-gap)     cmd_backlink_gap ;;
  relevant-pages)   cmd_relevant_pages ;;
  traffic)          cmd_traffic ;;
  referring)        cmd_referring ;;
  onpage)           cmd_onpage ;;
  onpage-status)    cmd_onpage_status ;;
  llm-mentions)     cmd_llm_mentions ;;
  *)                echo "Unknown command: $COMMAND"; usage ;;
esac
