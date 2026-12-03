#!/bin/bash
# Inset installer — installs or updates Inset without Gatekeeper prompts.
#
#   curl -fsSL https://github.com/eetwasherealongtimeago-wq/inset/releases/latest/download/install.sh | bash
#
# Options (pass after "bash -s --" when piping, e.g. "| bash -s -- --uninstall"):
#   --version vX.Y.Z   install a specific release instead of the latest
#   --dir PATH         install into PATH instead of /Applications
#   --no-open          don't launch Inset afterwards
#   --uninstall        remove Inset (keeps settings)
#   --purge            with --uninstall: also delete settings, history and sessions
#
# Why this works without a paid Apple developer account: macOS only shows the
# "can't verify the developer" warning for files marked as downloaded by a web
# browser (the quarantine flag). curl doesn't set that flag, and this script
# clears it just in case, so the ad-hoc-signed app opens normally.
set -euo pipefail

REPO="eetwasherealongtimeago-wq/inset"
APP_NAME="Inset"
VERSION="latest"
DEST="/Applications"
OPEN_AFTER=1
UNINSTALL=0
PURGE=0

while [ $# -gt 0 ]; do
    case "$1" in
        --version) VERSION="$2"; shift 2 ;;
        --dir) DEST="$2"; shift 2 ;;
        --no-open) OPEN_AFTER=0; shift ;;
        --uninstall) UNINSTALL=1; shift ;;
        --purge) PURGE=1; shift ;;
        -h|--help) sed -n '2,20p' "$0" 2>/dev/null || true; exit 0 ;;
        *) echo "Unknown option: $1" >&2; exit 2 ;;
    esac
done

bold() { printf '\033[1m%s\033[0m\n' "$*"; }
step() { printf '\033[38;5;209m==>\033[0m %s\n' "$*"; }
fail() { printf '\033[31merror:\033[0m %s\n' "$*" >&2; exit 1; }

[ "$(uname -s)" = "Darwin" ] || fail "Inset is a macOS app."
OS_MAJOR="$(sw_vers -productVersion | cut -d. -f1)"
[ "$OS_MAJOR" -ge 13 ] || fail "Inset needs macOS 13 (Ventura) or later; this Mac has $(sw_vers -productVersion)."

quit_running() {
    if pgrep -x "$APP_NAME" >/dev/null 2>&1; then
        step "Closing the running copy of $APP_NAME (your session is saved)"
        # Inset saves its session and closes its shells on SIGTERM.
        pkill -TERM -x "$APP_NAME" 2>/dev/null || true
        for _ in 1 2 3 4 5 6 7 8 9 10; do
            pgrep -x "$APP_NAME" >/dev/null 2>&1 || break
            sleep 0.5
        done
    fi
}

# An ad-hoc signature changes with every build, so macOS treats each update as
# a new app and forgets permissions such as Input Monitoring and Accessibility.
# Signing with a certificate that is created once and stays on this Mac keeps
# them. If anything here fails, the app simply stays ad-hoc signed.
SIGN_DIR="$HOME/Library/Application Support/$APP_NAME/Signing"
SIGN_NAME="Inset Local Signing"
SIGN_KEYCHAIN="$SIGN_DIR/signing.keychain-db"
SIGN_LOG="$SIGN_DIR/signing.log"

sign_locally() {
    local app="$1"
    [ "${INSET_NO_LOCAL_SIGNING:-0}" = 1 ] && return 0
    local info
    info="$(codesign -dv "$app" 2>&1 || true)"
    case "$info" in *Signature=adhoc*) ;; *) return 0 ;; esac   # already properly signed
    if (
        pwfile="$SIGN_DIR/keychain-password"
        mkdir -p "$SIGN_DIR" && chmod 700 "$SIGN_DIR" || exit 1
        : >"$SIGN_LOG"
        if [ ! -f "$SIGN_KEYCHAIN" ] || [ ! -s "$pwfile" ]; then
            security delete-keychain "$SIGN_KEYCHAIN" >>"$SIGN_LOG" 2>&1 || true
            rm -f "$SIGN_KEYCHAIN"
            ( umask 077; /usr/bin/openssl rand -hex 24 > "$pwfile" ) || exit 1
            pw="$(cat "$pwfile")"
            cat > "$SIGN_DIR/cert.cnf" <<CNF
[ req ]
distinguished_name = dn
x509_extensions = ext
prompt = no
[ dn ]
CN = $SIGN_NAME
[ ext ]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CNF
            /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 7300 -config "$SIGN_DIR/cert.cnf" \
                -keyout "$SIGN_DIR/key.pem" -out "$SIGN_DIR/cert.pem" >>"$SIGN_LOG" 2>&1 || { echo "failed at line $LINENO" >>"$SIGN_LOG"; exit 1; }
            /usr/bin/openssl pkcs12 -export -inkey "$SIGN_DIR/key.pem" -in "$SIGN_DIR/cert.pem" \
                -out "$SIGN_DIR/identity.p12" -passout "pass:$pw" -name "$SIGN_NAME" >>"$SIGN_LOG" 2>&1 || { echo "failed at line $LINENO" >>"$SIGN_LOG"; exit 1; }
            rm -f "$SIGN_DIR/key.pem" "$SIGN_DIR/cert.cnf"
            security create-keychain -p "$pw" "$SIGN_KEYCHAIN" >>"$SIGN_LOG" 2>&1 || { echo "failed at line $LINENO" >>"$SIGN_LOG"; exit 1; }
            security import "$SIGN_DIR/identity.p12" -k "$SIGN_KEYCHAIN" -P "$pw" -T /usr/bin/codesign >>"$SIGN_LOG" 2>&1 || { echo "failed at line $LINENO" >>"$SIGN_LOG"; exit 1; }
            rm -f "$SIGN_DIR/identity.p12"
            security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$pw" "$SIGN_KEYCHAIN" >>"$SIGN_LOG" 2>&1 || true
        fi
        pw="$(cat "$pwfile")"
        security unlock-keychain -p "$pw" "$SIGN_KEYCHAIN" >>"$SIGN_LOG" 2>&1 || { echo "failed at line $LINENO" >>"$SIGN_LOG"; exit 1; }
        security set-keychain-settings "$SIGN_KEYCHAIN" >>"$SIGN_LOG" 2>&1 || true
        security find-identity -p codesigning "$SIGN_KEYCHAIN" >>"$SIGN_LOG" 2>&1 || true
        # Sign by the certificate's SHA-1 so the name can't match anything else.
        ident="$(/usr/bin/openssl x509 -in "$SIGN_DIR/cert.pem" -noout -fingerprint -sha1 2>>"$SIGN_LOG" | sed 's/.*=//; s/://g')"
        [ -n "$ident" ] || ident="$SIGN_NAME"
        # codesign only finds identities in keychains on the search list, so add
        # ours just while signing and put the user's list back afterwards.
        saved=()
        while IFS= read -r k; do
            k="${k#"${k%%[![:space:]]*}"}"; k="${k#\"}"; k="${k%\"}"
            [ -n "$k" ] && [ "$k" != "$SIGN_KEYCHAIN" ] && saved+=("$k")
        done < <(security list-keychains -d user 2>>"$SIGN_LOG")
        security list-keychains -d user -s ${saved[@]+"${saved[@]}"} "$SIGN_KEYCHAIN" >>"$SIGN_LOG" 2>&1 || true
        codesign --force --sign "$ident" --keychain "$SIGN_KEYCHAIN" --preserve-metadata=entitlements "$app" >>"$SIGN_LOG" 2>&1 && rc=0 || rc=$?
        if [ ${#saved[@]} -gt 0 ]; then
            security list-keychains -d user -s "${saved[@]}" >>"$SIGN_LOG" 2>&1 || true
        fi
        [ $rc = 0 ] || { echo "failed at line $LINENO" >>"$SIGN_LOG"; exit 1; }
        codesign --verify --strict "$app" >>"$SIGN_LOG" 2>&1 || { echo "failed at line $LINENO" >>"$SIGN_LOG"; exit 1; }
    ); then
        echo "    Signed for this Mac, so permissions you grant stay granted after updates."
    else
        codesign --force --sign - --preserve-metadata=entitlements "$app" >/dev/null 2>&1 || true
    fi
    return 0
}

find_installed() {
    for d in "$DEST" /Applications "$HOME/Applications"; do
        [ -d "$d/$APP_NAME.app" ] && { echo "$d/$APP_NAME.app"; return; }
    done
}

if [ "$UNINSTALL" = 1 ]; then
    quit_running
    target="$(find_installed || true)"
    if [ -n "$target" ]; then
        step "Removing $target"
        rm -rf "$target"
    else
        echo "$APP_NAME isn't installed."
    fi
    if [ "$PURGE" = 1 ]; then
        step "Removing settings and history"
        security delete-keychain "$SIGN_KEYCHAIN" >/dev/null 2>&1 || true
        rm -rf "$HOME/Library/Application Support/$APP_NAME"
        defaults delete app.inset.Inset >/dev/null 2>&1 || true
    fi
    bold "$APP_NAME has been uninstalled."
    exit 0
fi

if [ "$VERSION" = "latest" ]; then
    URL="https://github.com/$REPO/releases/latest/download/$APP_NAME.app.zip"
else
    URL="https://github.com/$REPO/releases/download/$VERSION/$APP_NAME.app.zip"
fi

TMP="$(mktemp -d -t inset-install)"
trap 'rm -rf "$TMP"' EXIT

bold "Installing $APP_NAME ($VERSION)"
step "Downloading"
curl -fL --progress-bar --retry 3 -o "$TMP/$APP_NAME.zip" "$URL" || fail "Download failed from $URL"

step "Unpacking"
ditto -x -k "$TMP/$APP_NAME.zip" "$TMP/unpacked"
NEW_APP="$TMP/unpacked/$APP_NAME.app"
[ -d "$NEW_APP" ] || fail "The download didn't contain $APP_NAME.app."
codesign --verify --deep --strict "$NEW_APP" 2>/dev/null || fail "The downloaded app's signature is invalid; not installing it."

# Prefer /Applications; fall back to ~/Applications if it isn't writable.
[ "$DEST" = "/Applications" ] || mkdir -p "$DEST" 2>/dev/null || true
if [ ! -w "$DEST" ]; then
    if [ "$DEST" = "/Applications" ]; then
        DEST="$HOME/Applications"
        mkdir -p "$DEST"
        echo "    /Applications isn't writable for this account; using $DEST"
    else
        fail "$DEST isn't writable."
    fi
fi

quit_running
step "Installing into $DEST"
rm -rf "$DEST/$APP_NAME.app"
ditto "$NEW_APP" "$DEST/$APP_NAME.app"
xattr -dr com.apple.quarantine "$DEST/$APP_NAME.app" 2>/dev/null || true
sign_locally "$DEST/$APP_NAME.app"

INSTALLED_VERSION="$(defaults read "$DEST/$APP_NAME.app/Contents/Info" CFBundleShortVersionString 2>/dev/null || echo "?")"
bold "$APP_NAME $INSTALLED_VERSION is installed."
echo "    Show or hide it any time with ⌘⇧Space (Command-Shift-Space)."

if [ "$OPEN_AFTER" = 1 ]; then
    open "$DEST/$APP_NAME.app"
fi
