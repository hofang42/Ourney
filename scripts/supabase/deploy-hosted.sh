#!/usr/bin/env bash
# Deploys the Ourney backend to a HOSTED Supabase project (docs/runbooks/hosted-supabase.md).
#
#   SUPABASE_ACCESS_TOKEN=... SUPABASE_PROJECT_REF=... SUPABASE_DB_PASSWORD=... \
#     bash scripts/supabase/deploy-hosted.sh [--dry-run] [--include-all]
#
# Steps: link -> db push (supabase/migrations) -> functions deploy -> optional SMTP (H2) -> Auth config -> PostgREST db_schemas.
# --dry-run only links and runs `supabase db push --dry-run`; nothing is changed on the project.
# --include-all passes `--include-all` to db push, so local migrations numbered BELOW the newest one
#   already on the remote (merged out of order) are applied too. Without it db push refuses with
#   "Found local migration files to be inserted before the last migration on remote database".
#   Check those migrations are safe to run after the newer ones before using it.
# Idempotent: db push applies only new migrations, functions deploy overwrites, the Auth config and
# SMTP PATCHes set the same values again.
#
# Auth config (always, on every real deploy): the app signs in with a 6-digit email OTP, so the
# hosted project must send CODE emails (supabase/templates/*.html, subjects from config.toml) and
# use a real site_url instead of the default http://localhost:3000. Also sets the OTP length (6),
# expiry (3600 s) and mailer_autoconfirm (same as local enable_confirmations = false).
#   AUTH_SITE_URL (default https://ourney.tech)  always sent as site_url (https:// only)
#   AUTH_URI_ALLOW_LIST (optional, comma-separated)  sent as uri_allow_list ONLY when set, so redirect
#     URLs added by hand in the dashboard are never overwritten. Each entry is https://... or a custom
#     scheme such as ourney://...
# The magic_link, confirmation and recovery templates are code-based; invite/email_change keep
# the default link emails. Env, templates and subjects are validated before any supabase call.
#
# Optional SMTP (all four required together, otherwise the script fails before doing anything):
#   SMTP_HOST SMTP_USER SMTP_PASS SMTP_SENDER_EMAIL
#   SMTP_PORT (default 465)  SMTP_SENDER_NAME (default Ourney)  SMTP_RATE_LIMIT (default 30, mails/hour)
#
# Secrets are only read from the environment: never printed and never passed as command-line
# arguments (supabase CLI and jq read them from env; curl gets them via stdin / a config fd).
set -euo pipefail

usage() {
  echo "Usage: $0 [--dry-run] [--include-all]" >&2
}

DRY_RUN=0
PUSH_ARGS=()
for arg in "$@"; do
  case "$arg" in
    --dry-run) DRY_RUN=1 ;;
    --include-all) PUSH_ARGS+=(--include-all) ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      echo "error: unknown argument: $arg" >&2
      usage
      exit 2
      ;;
  esac
done

# --- 1. Required environment ------------------------------------------------------------------
missing=()
for v in SUPABASE_ACCESS_TOKEN SUPABASE_PROJECT_REF SUPABASE_DB_PASSWORD; do
  if [ -z "${!v:-}" ]; then missing+=("$v"); fi
done
if [ "${#missing[@]}" -gt 0 ]; then
  echo "error: missing required environment variable(s): ${missing[*]}" >&2
  exit 1
fi

# --- 2. SMTP variables: all or nothing (validated up front, also in --dry-run) ------------------
smtp_set=()
smtp_unset=()
for v in SMTP_HOST SMTP_USER SMTP_PASS SMTP_SENDER_EMAIL; do
  if [ -n "${!v:-}" ]; then smtp_set+=("$v"); else smtp_unset+=("$v"); fi
done
APPLY_SMTP=0
if [ "${#smtp_set[@]}" -eq 4 ]; then
  APPLY_SMTP=1
elif [ "${#smtp_set[@]}" -gt 0 ]; then
  echo "error: partial SMTP configuration. Set all of SMTP_HOST SMTP_USER SMTP_PASS SMTP_SENDER_EMAIL" \
    "or none. Missing: ${smtp_unset[*]}" >&2
  exit 1
fi

SMTP_PORT="${SMTP_PORT:-465}"
SMTP_SENDER_NAME="${SMTP_SENDER_NAME:-Ourney}"
SMTP_RATE_LIMIT="${SMTP_RATE_LIMIT:-30}"
AUTH_SITE_URL="${AUTH_SITE_URL:-https://ourney.tech}"

# The token must be a single clean word (it is also written into a curl config file below).
# Checked before ANY supabase call so a bad secret fails early.
bad_token_re='[[:space:]"\\]'
if [[ "$SUPABASE_ACCESS_TOKEN" =~ $bad_token_re ]]; then
  echo "error: SUPABASE_ACCESS_TOKEN contains whitespace, a quote or a backslash (bad secret value?)" >&2
  exit 1
fi

if [ "$APPLY_SMTP" -eq 1 ]; then
  case "$SMTP_PORT" in '' | *[!0-9]*)
    echo "error: SMTP_PORT must be a number" >&2
    exit 1
    ;;
  esac
  case "$SMTP_RATE_LIMIT" in '' | *[!0-9]*)
    echo "error: SMTP_RATE_LIMIT must be a number" >&2
    exit 1
    ;;
  esac
  # Normalise (e.g. 030 -> 30) so jq's tonumber never sees leading zeros.
  SMTP_RATE_LIMIT=$((10#$SMTP_RATE_LIMIT))
fi

# The API base URL can be overridden for tests, but only to https or a loopback http server,
# so the access token can never be sent in clear text to a remote host.
SUPABASE_API_URL="${SUPABASE_API_URL:-https://api.supabase.com}"
api_re='^(https://[^/]|http://(127\.0\.0\.1|localhost)(:[0-9]+)?(/|$))'
if ! [[ "$SUPABASE_API_URL" =~ $api_re ]]; then
  echo "error: SUPABASE_API_URL must start with https:// (or http://127.0.0.1 / http://localhost)" >&2
  exit 1
fi

# Auth URLs: site_url must be https:// with no comma/whitespace. Allow-list entries (optional,
# comma-separated) are https:// or a custom scheme (ourney://...), each without whitespace.
site_re='^https://[^,[:space:]]+$'
if ! [[ "$AUTH_SITE_URL" =~ $site_re ]]; then
  echo "error: AUTH_SITE_URL must start with https:// and contain no comma or whitespace" >&2
  exit 1
fi
AUTH_URI_ALLOW_LIST="${AUTH_URI_ALLOW_LIST:-}"
if [ -n "$AUTH_URI_ALLOW_LIST" ]; then
  entry_re='^(https://|[a-z][a-z0-9+.-]*://)[^,[:space:]]+$'
  IFS=',' read -r -a allow_entries <<< "$AUTH_URI_ALLOW_LIST"
  for entry in "${allow_entries[@]}"; do
    if ! [[ "$entry" =~ $entry_re ]] || [[ "$entry" == http://* ]]; then
      echo "error: AUTH_URI_ALLOW_LIST entries must be comma-separated https:// or custom-scheme URLs without whitespace" >&2
      exit 1
    fi
  done
  case "$AUTH_URI_ALLOW_LIST" in *, | ,*)
    echo "error: AUTH_URI_ALLOW_LIST has an empty entry" >&2
    exit 1
    ;;
  esac
fi

# --- 3. Tools ---------------------------------------------------------------------------------
tools=(supabase)
if [ "$DRY_RUN" -eq 0 ]; then tools+=(jq curl); fi
for t in "${tools[@]}"; do
  if ! command -v "$t" > /dev/null 2>&1; then
    echo "error: required tool not found on PATH: $t" >&2
    exit 1
  fi
done

# The CLI reads both from the environment (link and db push use SUPABASE_DB_PASSWORD as the
# database password), so no secret is ever passed on a command line.
export SUPABASE_ACCESS_TOKEN SUPABASE_DB_PASSWORD

# Run from the repo root so `supabase/` (config.toml, migrations, functions) is found.
cd "$(dirname "${BASH_SOURCE[0]}")/../.."

# Subject of an auth email template, read from supabase/config.toml (single source of truth).
toml_subject() {
  awk -v sect="[auth.email.template.$1]" '
    /^\[/ { in_sect = ($0 == sect); next }
    in_sect && /^subject[[:space:]]*=/ { sub(/^subject[[:space:]]*=[[:space:]]*"/, ""); sub(/"[[:space:]]*$/, ""); print; exit }
  ' supabase/config.toml
}

# [auth.sms] template, read from supabase/config.toml (single source of truth).
toml_sms_template() {
  awk '
    /^\[/ { in_sect = ($0 == "[auth.sms]"); next }
    in_sect && /^template[[:space:]]*=/ { sub(/^template[[:space:]]*=[[:space:]]*"/, ""); sub(/"[[:space:]]*$/, ""); print; exit }
  ' supabase/config.toml
}

# PATCH the project's Auth config; the JSON body comes from stdin. The token goes to curl through a
# config read from a process substitution, so it is not in curl's argv either. Only the API's
# `.message` is shown on failure, never the whole body.
patch_auth_config() {
  local what="$1" response msg
  if ! response="$(
    curl --silent --show-error --fail-with-body -X PATCH \
      --config <(printf 'header = "Authorization: Bearer %s"\n' "$SUPABASE_ACCESS_TOKEN") \
      -H 'Content-Type: application/json' \
      --data-binary @- \
      "$SUPABASE_API_URL/v1/projects/$SUPABASE_PROJECT_REF/config/auth"
  )"; then
    msg="$(printf '%s' "$response" | jq -r '.message // empty' 2> /dev/null || true)"
    echo "error: $what update failed${msg:+: $msg}" >&2
    exit 1
  fi
}

# PATCH the project's PostgREST config (db_schema) using the same secret-safe curl pattern.
# Official Supabase Management API docs: https://supabase.com/docs/reference/api/v1-update-postgrest-config
patch_postgrest_config() {
  local response msg
  if ! response="$(
    curl --silent --show-error --fail-with-body -X PATCH \
      --config <(printf 'header = "Authorization: Bearer %s"\n' "$SUPABASE_ACCESS_TOKEN") \
      -H 'Content-Type: application/json' \
      --data-binary @- \
      "$SUPABASE_API_URL/v1/projects/$SUPABASE_PROJECT_REF/postgrest"
  )"; then
    msg="$(printf '%s' "$response" | jq -r '.message // empty' 2> /dev/null || true)"
    echo "error: PostgREST config update failed${msg:+: $msg}" >&2
    exit 1
  fi
}

# Email templates and subjects are checked now, before any supabase call, so a bad template can
# never abort a deploy halfway. Templates are plain files in the repo (not secrets).
magic_file=supabase/templates/magic_link.html
confirm_file=supabase/templates/confirmation.html
recovery_file=supabase/templates/recovery.html
for f in "$magic_file" "$confirm_file" "$recovery_file"; do
  if [ ! -s "$f" ]; then
    echo "error: missing or empty email template: $f" >&2
    exit 1
  fi
done
magic_subject="$(toml_subject magic_link)"
confirm_subject="$(toml_subject confirmation)"
recovery_subject="$(toml_subject recovery)"
for s in "$magic_subject" "$confirm_subject" "$recovery_subject"; do
  if [ -z "$s" ] || [[ "$s" == *'"'* ]] || [[ "$s" == *'#'* ]]; then
    echo "error: bad or missing email template subject in supabase/config.toml (empty, or contains \" or #)" >&2
    exit 1
  fi
done
sms_template="$(toml_sms_template)"
if [ -z "$sms_template" ] || [[ "$sms_template" == *'"'* ]] || [[ "$sms_template" == *'#'* ]]; then
  echo "error: bad or missing [auth.sms] template in supabase/config.toml (empty, or contains \" or #)" >&2
  exit 1
fi

# --- 4. Link + migrations ---------------------------------------------------------------------
echo "==> Linking project $SUPABASE_PROJECT_REF"
supabase link --project-ref "$SUPABASE_PROJECT_REF"

if [ "$DRY_RUN" -eq 1 ]; then
  echo "==> Dry run: migrations that would be applied"
  supabase db push --dry-run ${PUSH_ARGS[@]+"${PUSH_ARGS[@]}"}
  echo "Dry run finished. Nothing was changed on the project."
  exit 0
fi

echo "==> Applying migrations (db push)"
supabase db push --yes ${PUSH_ARGS[@]+"${PUSH_ARGS[@]}"}

# --- 5. Edge functions ------------------------------------------------------------------------
# delete-account: needs the caller's JWT (it authenticates the user itself and deletes THAT user),
#   so the gateway keeps verify_jwt on (default; config.toml also says verify_jwt = true).
# public-journey: read-only JSON for anonymous viewers of a shared link. The code expects NO
#   Authorization header (access is gated by the revocable journeys.public_token), so the gateway
#   must not demand a JWT: --no-verify-jwt (config.toml has verify_jwt = false as well).
echo "==> Deploying function delete-account"
supabase functions deploy delete-account --project-ref "$SUPABASE_PROJECT_REF"

echo "==> Deploying function public-journey (anonymous access)"
supabase functions deploy public-journey --project-ref "$SUPABASE_PROJECT_REF" --no-verify-jwt

echo "==> Deploying function storage-purge-sweep (token-gated)"
supabase functions deploy storage-purge-sweep --project-ref "$SUPABASE_PROJECT_REF" --no-verify-jwt

# waitlist-signup: landing beta form, anonymous visitors (see docs/runbooks/landing-waitlist.md).
echo "==> Deploying function waitlist-signup (anonymous access)"
supabase functions deploy waitlist-signup --project-ref "$SUPABASE_PROJECT_REF" --no-verify-jwt

echo "==> Deploying function notify-moderation (webhook token)"
supabase functions deploy notify-moderation --project-ref "$SUPABASE_PROJECT_REF" --no-verify-jwt

# admin-action: authenticated admin side-effects (verifies caller JWT + admin.me(); see docs/runbooks/admin-dashboard.md).
echo "==> Deploying function admin-action"
supabase functions deploy admin-action --project-ref "$SUPABASE_PROJECT_REF"

# --- 6. Optional SMTP (H2): must come BEFORE the email templates --------------------------------------------------------------------
if [ "$APPLY_SMTP" -eq 1 ]; then
  # shellcheck disable=SC2153  # SMTP_HOST is set: APPLY_SMTP=1 only when all four SMTP_* are non-empty
  echo "==> Applying custom SMTP to Auth (host: $SMTP_HOST, port: $SMTP_PORT, sender: $SMTP_SENDER_EMAIL)"
  # Values reach jq through the environment ($ENV), never as arguments, so no secret appears in a
  # command line. smtp_port is a string in the Management API; rate_limit_email_sent is an integer.
  export SMTP_HOST SMTP_PORT SMTP_USER SMTP_PASS SMTP_SENDER_EMAIL SMTP_SENDER_NAME SMTP_RATE_LIMIT
  jq -n \
    '{smtp_host: $ENV.SMTP_HOST, smtp_port: $ENV.SMTP_PORT, smtp_user: $ENV.SMTP_USER,
      smtp_pass: $ENV.SMTP_PASS, smtp_admin_email: $ENV.SMTP_SENDER_EMAIL,
      smtp_sender_name: $ENV.SMTP_SENDER_NAME,
      rate_limit_email_sent: ($ENV.SMTP_RATE_LIMIT | tonumber)}' |
    patch_auth_config "SMTP"
  echo "SMTP applied."
else
  echo "==> SMTP_* not set: leaving Auth SMTP settings untouched"
fi

# --- 7. Auth config: OTP code emails (always) --------------------------------------------------
# Default hosted templates send a magic LINK built from the default Site URL (http://localhost:3000);
# the app expects a 6-digit code. Templates are plain files in the repo (not secrets).
echo "==> Applying Auth config (OTP code emails, site_url $AUTH_SITE_URL)"
export AUTH_SITE_URL AUTH_URI_ALLOW_LIST
# uri_allow_list is only sent when AUTH_URI_ALLOW_LIST is set (never overwrite dashboard entries).
body="$(
  jq -n \
    --arg magic_subject "$magic_subject" --arg confirm_subject "$confirm_subject" \
    --arg recovery_subject "$recovery_subject" --arg sms_template "$sms_template" \
    --rawfile magic_html "$magic_file" --rawfile confirm_html "$confirm_file" \
    --rawfile recovery_html "$recovery_file" \
    '{site_url: $ENV.AUTH_SITE_URL,
      mailer_otp_length: 6, mailer_otp_exp: 3600, mailer_autoconfirm: true,
      security_update_password_require_reauthentication: true,
      sms_otp_length: 6, sms_template: $sms_template,
      mailer_subjects_magic_link: $magic_subject,
      mailer_templates_magic_link_content: $magic_html,
      mailer_subjects_confirmation: $confirm_subject,
      mailer_templates_confirmation_content: $confirm_html,
      mailer_subjects_recovery: $recovery_subject,
      mailer_templates_recovery_content: $recovery_html}
     + (if ($ENV.AUTH_URI_ALLOW_LIST // "") != "" then {uri_allow_list: $ENV.AUTH_URI_ALLOW_LIST} else {} end)'
)"
if [ -z "$body" ]; then
  echo "error: could not build the Auth config request body" >&2
  exit 1
fi
printf '%s' "$body" | patch_auth_config "Auth config"
echo "Auth config applied."

# --- 8. PostgREST config: expose RPC-only admin schema (always) -------------------------------
# `supabase db push` does not push [api].schemas from supabase/config.toml to hosted PostgREST.
echo "==> Applying PostgREST config (db_schema: public, graphql_public, admin)"
jq -n '{db_schema: "public,graphql_public,admin"}' | patch_postgrest_config
echo "PostgREST config applied."

echo "Deploy finished."
