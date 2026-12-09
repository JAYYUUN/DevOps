#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C
umask 077

fail() {
  printf '[ERROR] %s\n' "$*" >&2
  exit 1
}

dry_run=false
case "${1:-}" in
  '') ;;
  --dry-run) dry_run=true ;;
  *) fail "Usage: bash $0 [--dry-run]" ;;
esac
(( $# <= 1 )) || fail "Usage: bash $0 [--dry-run]"

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
config="$script_dir/ncp_object_copy.env"
[[ -r "$config" ]] || fail "Missing setup file: $config"
source "$config"

: "${SOURCE_BUCKET:?Set SOURCE_BUCKET in the setup file}"
: "${DESTINATION_BUCKET:?Set DESTINATION_BUCKET in the setup file}"
: "${NCP_ENDPOINT:?Set NCP_ENDPOINT in the setup file}"
: "${NCP_REGION:?Set NCP_REGION in the setup file}"
: "${NCP_ACCESS_KEY_ID:?Set NCP_ACCESS_KEY_ID in the setup file}"
: "${NCP_SECRET_ACCESS_KEY:?Set NCP_SECRET_ACCESS_KEY in the setup file}"

for bucket in "$SOURCE_BUCKET" "$DESTINATION_BUCKET"; do
  [[ "$bucket" =~ ^[a-z0-9][a-z0-9.-]*[a-z0-9]$ ]] ||
    fail "Enter a bucket name without s3:// or a path: $bucket"
done
[[ "$SOURCE_BUCKET" != "$DESTINATION_BUCKET" ]] || fail 'Use two different buckets.'
[[ "$NCP_ENDPOINT" =~ ^https://[a-z0-9.-]+\.gov-ncloudstorage\.com/?$ ]] ||
  fail 'Enter an HTTPS NCP public-sector Object Storage endpoint.'
[[ "$NCP_ACCESS_KEY_ID" != CHANGE_ME && "$NCP_SECRET_ACCESS_KEY" != CHANGE_ME ]] ||
  fail 'Replace both credential placeholders with your NCP keys.'

command -v curl >/dev/null || fail 'Install curl (7.75 or newer).'
command -v xmlstarlet >/dev/null || fail 'Install xmlstarlet.'
[[ $(curl -q --help all) == *--aws-sigv4* ]] ||
  fail 'Install a curl version that supports --aws-sigv4 (7.75 or newer).'

endpoint=${NCP_ENDPOINT%/}
work_dir=$(mktemp -d)
trap 'rm -rf -- "$work_dir"' EXIT
response="$work_dir/response.xml"

# Pass credentials through curl's standard input so they stay out of its arguments.
curl_user="$NCP_ACCESS_KEY_ID:$NCP_SECRET_ACCESS_KEY"
[[ "$curl_user" != *$'\r'* && "$curl_user" != *$'\n'* ]] ||
  fail 'Credentials must be on one line.'
curl_user=${curl_user//\\/\\\\}
curl_user=${curl_user//\"/\\\"}

request() {
  : > "$response" || return 1
  printf 'user = "%s"\n' "$curl_user" |
    curl -q --config - --silent --show-error --fail-with-body \
      --globoff --connect-timeout 10 --max-time 300 \
      --aws-sigv4 "aws:amz:$NCP_REGION:s3" --output "$response" "$@"
}

xml_value() {
  xmlstarlet sel -t -v "$1" "$response"
}

show_api_error() {
  local code message
  if [[ ! -s "$response" ]]; then
    printf '[ERROR] %s (no API response)\n' "$1" >&2
    return
  fi
  code=$(xml_value "/*/*[local-name()='Code']" 2>/dev/null) || code=''
  message=$(xml_value "/*/*[local-name()='Message']" 2>/dev/null) || message=''
  printf '[ERROR] %s %s %s\n' "$1" "$code" "$message" >&2
}

urlencode() {
  local value=$1 index char
  for (( index = 0; index < ${#value}; index++ )); do
    char=${value:index:1}
    case "$char" in
      [a-zA-Z0-9.~_-]) printf '%s' "$char" ;;
      *) printf '%%%02X' "'$char" ;;
    esac
  done
}

list_bucket() {
  local bucket=$1 output=$2 token='' next_token truncated query
  local key_xpath="/*/*[local-name()='Contents']/*[local-name()='Key']"
  : > "$output"

  while true; do
    query='list-type=2'
    if [[ -n "$token" ]]; then
      query="continuation-token=$(urlencode "$token")&$query"
    fi
    if ! request "$endpoint/$bucket?$query"; then
      show_api_error "ListObjectsV2 $bucket"
      return 1
    fi
    [[ $(xml_value 'local-name(/*)') == ListBucketResult ]] ||
      fail "Unexpected list response for $bucket."
    if [[ $(xml_value "count($key_xpath)") != 0 ]]; then
      xmlstarlet sel -N 'str=http://exslt.org/strings' \
        -t -m "$key_xpath" -v 'str:encode-uri(., true())' -n "$response" >> "$output"
    fi
    truncated=$(xml_value "/*/*[local-name()='IsTruncated']")
    case "$truncated" in
      false) break ;;
      true)
        next_token=$(xml_value "/*/*[local-name()='NextContinuationToken']")
        [[ -n "$next_token" && "$next_token" != "$token" ]] ||
          fail "Invalid continuation token for $bucket."
        token=$next_token
        ;;
      *) fail "Invalid pagination response for $bucket." ;;
    esac
  done

  sort -u -o "$output" "$output"
}

list_bucket "$SOURCE_BUCKET" "$work_dir/source"
list_bucket "$DESTINATION_BUCKET" "$work_dir/destination"
comm -23 "$work_dir/source" "$work_dir/destination" > "$work_dir/pending"

source_count=$(wc -l < "$work_dir/source")
destination_count=$(wc -l < "$work_dir/destination")
pending_count=$(wc -l < "$work_dir/pending")
printf 'A=%d B=%d skipped=%d pending=%d\n' \
  "$source_count" "$destination_count" "$((source_count - pending_count))" "$pending_count"

copied=0
failed=0
while IFS= read -r key; do
  if "$dry_run"; then
    printf '[DRY-RUN] %s\n' "$key"
    continue
  fi

  # Keep slash separators and encode punctuation left unescaped by EXSLT.
  object_path=${key//%2[Ff]//}
  object_path=${object_path//!/%21}
  object_path=${object_path//\*/%2A}
  object_path=${object_path//\'/%27}
  object_path=${object_path//\(/%28}
  object_path=${object_path//\)/%29}
  if [[ "/$object_path/" == *'/./'* || "/$object_path/" == *'/../'* ]]; then
    printf '[ERROR] curl cannot safely copy a key with a dot path segment: %s\n' "$key" >&2
    failed=$((failed + 1))
    continue
  fi
  if request --request PUT --header 'Content-Length: 0' \
      --header "x-amz-copy-source: /$SOURCE_BUCKET/$object_path" \
      "$endpoint/$DESTINATION_BUCKET/$object_path" &&
      [[ $(xml_value 'local-name(/*)') == CopyObjectResult ]]; then
    printf '[COPIED] %s\n' "$key"
    copied=$((copied + 1))
  else
    show_api_error "CopyObject $key"
    failed=$((failed + 1))
  fi
done < "$work_dir/pending"

if ! "$dry_run"; then
  printf 'copied=%d failed=%d\n' "$copied" "$failed"
fi
(( failed == 0 ))
