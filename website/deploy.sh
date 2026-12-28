#!/usr/bin/env bash
# Upload the Grove website (grovegame.app) to its host.
#
# Run from a Mac:   website/deploy.sh [--dry-run] [--no-backup] [file ...]
#
# Server details live in website/.deploy.env (git-ignored; copy
# website/deploy.env.example). The password is never stored in the repo:
#   - FTP / FTPS: read from the macOS Keychain item "grove-deploy"
#       security add-generic-password -s grove-deploy -a "$USER_NAME" -w
#   - SFTP: uses your SSH key (ssh-agent / ~/.ssh/config).
#
# By default it first downloads the server's current copy of each file into
# website/.backup/<timestamp>/ so any upload can be rolled back, then uploads,
# then checks the live site. It only ever uploads the files listed below;
# nothing on the server is deleted.
set -euo pipefail

cd "$(dirname "$0")"

FILES_DEFAULT="index.html privacy.html press.html hero-hedgehog.mp4 hero-hedgehog.webm"
DRY_RUN=0
BACKUP=1
FILES=""
for arg in "$@"; do
  case "$arg" in
    --dry-run)   DRY_RUN=1 ;;
    --no-backup) BACKUP=0 ;;
    -h|--help)   sed -n '2,17p' "$0"; exit 0 ;;
    *)           FILES="$FILES $arg" ;;
  esac
done
FILES="${FILES:-$FILES_DEFAULT}"

if [ ! -f .deploy.env ]; then
  echo "Missing website/.deploy.env — copy website/deploy.env.example and fill it in." >&2
  exit 1
fi
# shellcheck disable=SC1091
. ./.deploy.env
: "${PROTOCOL:?set PROTOCOL in .deploy.env (sftp, ftp or ftps)}"
: "${HOST:?set HOST in .deploy.env}"
: "${USER_NAME:?set USER_NAME in .deploy.env}"
: "${REMOTE_DIR:?set REMOTE_DIR in .deploy.env (the folder holding index.html)}"
SITE_URL="${SITE_URL:-https://grovegame.app}"

for f in $FILES; do
  [ -f "$f" ] || { echo "No such file: website/$f" >&2; exit 1; }
done

echo "Deploying to $PROTOCOL://$HOST$( [ -n "${PORT:-}" ] && echo ":$PORT")/${REMOTE_DIR#/}"
for f in $FILES; do printf '  %-20s %8s bytes\n' "$f" "$(wc -c < "$f" | tr -d ' ')"; done
if [ "$DRY_RUN" = 1 ]; then echo "(dry run: nothing sent)"; exit 0; fi

STAMP="$(date +%Y%m%d-%H%M%S)"
BACKUP_DIR=".backup/$STAMP"

case "$PROTOCOL" in
  sftp)
    BATCH="$(mktemp)"; trap 'rm -f "$BATCH"' EXIT
    {
      echo "cd \"$REMOTE_DIR\""
      if [ "$BACKUP" = 1 ]; then
        mkdir -p "$BACKUP_DIR"
        for f in $FILES; do echo "-get \"$f\" \"$BACKUP_DIR/$f\""; done
      fi
      for f in $FILES; do echo "put \"$f\""; done
    } > "$BATCH"
    sftp -b "$BATCH" ${PORT:+-P "$PORT"} "$USER_NAME@$HOST"
    ;;
  ftp|ftps)
    PASS="$(security find-generic-password -s grove-deploy -a "$USER_NAME" -w 2>/dev/null || true)"
    [ -n "$PASS" ] || { echo "No Keychain item 'grove-deploy' for $USER_NAME. Add it with:
  security add-generic-password -s grove-deploy -a \"$USER_NAME\" -w" >&2; exit 1; }
    # Credentials go through a private netrc file, never the command line.
    NETRC="$(mktemp)"; trap 'rm -f "$NETRC"' EXIT; chmod 600 "$NETRC"
    printf 'machine %s login %s password %s\n' "$HOST" "$USER_NAME" "$PASS" > "$NETRC"
    unset PASS
    BASE="ftp://$HOST${PORT:+:$PORT}/${REMOTE_DIR#/}"
    BASE="${BASE%/}"
    TLS=""; [ "$PROTOCOL" = ftps ] && TLS="--ssl-reqd"
    if [ "$BACKUP" = 1 ]; then
      mkdir -p "$BACKUP_DIR"
      for f in $FILES; do
        curl -sS $TLS --netrc-file "$NETRC" -o "$BACKUP_DIR/$f" "$BASE/$f" \
          || { echo "  (no existing $f on the server — nothing to back up)"; rm -f "$BACKUP_DIR/$f"; }
      done
    fi
    for f in $FILES; do
      echo "  uploading $f"
      curl -sS $TLS --netrc-file "$NETRC" --ftp-create-dirs -T "$f" "$BASE/$f"
    done
    ;;
  *) echo "PROTOCOL must be sftp, ftp or ftps" >&2; exit 1 ;;
esac

[ "$BACKUP" = 1 ] && echo "Backed up the server's previous copies to website/$BACKUP_DIR"

echo "Checking $SITE_URL …"
for f in $FILES; do
  url="$SITE_URL/$f"; [ "$f" = index.html ] && url="$SITE_URL/"
  code="$(curl -s -o /dev/null -w '%{http_code}' -H 'Cache-Control: no-cache' "$url?v=$STAMP")"
  printf '  %-20s HTTP %s\n' "$f" "$code"
done
if curl -s -H 'Cache-Control: no-cache' "$SITE_URL/?v=$STAMP" | grep -q 'hero-hedgehog.mp4'; then
  echo "Live home page has the new hero demo."
else
  echo "Warning: the live home page doesn't show the new hero yet (a CDN cache may still be serving the old one)." >&2
fi
