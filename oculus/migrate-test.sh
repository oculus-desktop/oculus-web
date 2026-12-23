#!/bin/bash
# Checks oculus-web-migrate against made-up folders (never real data). usage: migrate-test.sh <path to oculus-web-migrate>
set -u
BIN=$1
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

OLD=org.gnome.Epiphany; NEW=com.oculusdesktop.web
mkold() { # builds a made-up old app folder in $1
    local r=$1
    mkdir -p "$r/data/epiphany" "$r/data/keyrings" "$r/config/epiphany" "$r/config/glib-2.0/settings" \
        "$r/data/$OLD.WebApp_abc123" "$r/config/$OLD.WebApp_abc123" "$r/cache/epiphany/WebKitCache"
    echo history > "$r/data/epiphany/ephy-history.db"; echo wal > "$r/data/epiphany/ephy-history.db-wal"
    echo cookies > "$r/data/epiphany/cookies.sqlite"; echo keys > "$r/data/keyrings/default.keyring"
    echo cfg > "$r/config/epiphany/x"; printf '[org/gnome/epiphany]\nfoo=1\n' > "$r/config/glib-2.0/settings/keyfile"
    echo cache > "$r/cache/epiphany/WebKitCache/c"
    printf '[Desktop Entry]\nExec=flatpak run --command=epiphany %s --application-mode --profile=/x/%s.WebApp_abc123\nStartupWMClass=%s.WebApp_abc123\n' \
        $OLD $OLD $OLD > "$r/data/$OLD.WebApp_abc123/$OLD.WebApp_abc123.desktop"
    : > "$r/data/$OLD.WebApp_abc123/.app"
}
run() { # $1 = case dir, rest: extra args
    local c=$1; shift
    XDG_DATA_HOME=$c/new/data XDG_CONFIG_HOME=$c/new/config XDG_CACHE_HOME=$c/new/cache \
        "$BIN" --new-app-id $NEW --old-root "$c/old" "$@"
}

# 1. A fresh new app and an old one with data
C=$T/one; mkdir -p "$C/new/data" "$C/new/config" "$C/new/cache"; mkold "$C/old"
before=$(cd "$C/old" && find . -type f | sort | xargs sha256sum | sha256sum)
run "$C"; check "exit 0" "[ $? -eq 0 ]"
check "history copied" "[ \"\$(cat $C/new/data/epiphany/ephy-history.db)\" = history ]"
check "wal copied" "[ -f $C/new/data/epiphany/ephy-history.db-wal ]"
check "keyring copied" "[ -f $C/new/data/keyrings/default.keyring ]"
check "config copied" "[ -f $C/new/config/epiphany/x ]"
check "settings copied" "grep -q foo=1 $C/new/config/glib-2.0/settings/keyfile"
check "cache not copied" "[ ! -e $C/new/cache/epiphany ]"
check "marker written" "[ -f $C/new/data/epiphany/.oculus-migrated ]"
check "web app dir renamed" "[ -d $C/new/data/$NEW.WebApp_abc123 ] && [ ! -e $C/new/data/$OLD.WebApp_abc123 ]"
check "web app config renamed" "[ -d $C/new/config/$NEW.WebApp_abc123 ]"
check "launcher renamed and rewritten" "grep -q \"command=epiphany $NEW \" $C/new/data/$NEW.WebApp_abc123/$NEW.WebApp_abc123.desktop && ! grep -q $OLD $C/new/data/$NEW.WebApp_abc123/$NEW.WebApp_abc123.desktop"
check "window class rewritten" "grep -q StartupWMClass=$NEW.WebApp_abc123 $C/new/data/$NEW.WebApp_abc123/$NEW.WebApp_abc123.desktop"
check "old folder untouched" "[ \"\$(cd $C/old && find . -type f | sort | xargs sha256sum | sha256sum)\" = \"$before\" ]"
check "no staging left" "[ ! -e $C/new/data/.oculus-migrate-staging ]"

# 2. Running again changes nothing
snap=$(cd "$C/new" && find . -type f | sort | xargs sha256sum | sha256sum)
run "$C"; check "second run: exit 0" "[ $? -eq 0 ]"
check "second run: nothing changes" "[ \"\$(cd $C/new && find . -type f | sort | xargs sha256sum | sha256sum)\" = \"$snap\" ]"

# 3. A profile that is already there is never overwritten
C=$T/two; mkdir -p "$C/new/data/epiphany" "$C/new/config" "$C/new/cache"; mkold "$C/old"
echo mine > "$C/new/data/epiphany/ephy-history.db"; mkdir -p "$C/new/data/$OLD.WebApp_zzz"  # moved here by Flatpak with the old data
run "$C"
check "existing history kept" "[ \"\$(cat $C/new/data/epiphany/ephy-history.db)\" = mine ]"
check "existing: keyring not copied" "[ ! -e $C/new/data/keyrings ]"
check "existing: marker says so" "grep -q 'existing profile' $C/new/data/epiphany/.oculus-migrated"
check "existing: web apps still renamed" "[ -d $C/new/data/$NEW.WebApp_zzz ] && [ ! -e $C/new/data/$OLD.WebApp_zzz ]"

# 4. Nothing to migrate: no marker, no error
C=$T/three; mkdir -p "$C/new/data" "$C/new/config" "$C/new/cache" "$C/old"
run "$C"; check "no old data: exit 0" "[ $? -eq 0 ]"
check "no old data: no marker" "[ ! -e $C/new/data/epiphany/.oculus-migrated ]"

# 5. A new app that started once and made an empty-ish profile folder: kept as a backup, not lost
C=$T/four; mkdir -p "$C/new/data/epiphany" "$C/new/config" "$C/new/cache"; mkold "$C/old"
echo fresh > "$C/new/data/epiphany/something"
run "$C"
check "fresh folder kept as backup" "[ -f $C/new/data/epiphany.before-migration/something ]"
check "history copied over it" "[ -f $C/new/data/epiphany/ephy-history.db ]"

exit $fail
