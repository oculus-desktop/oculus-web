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
    echo cfg > "$r/config/epiphany/x"
    cat > "$r/config/glib-2.0/settings/keyfile" <<KEYS
[org/gnome/epiphany]
foo=1
search='https://duckduckgo.com/?q=%s&t=epiphany'
[org/gnome/epiphany/web-apps/org.gnome.Epiphany.WebApp_abc123/webapp]
system=false
KEYS
    echo cache > "$r/cache/epiphany/WebKitCache/c"
    mkdir -p "$r/cache/epiphany/thumbnails"
    echo old-a > "$r/cache/epiphany/thumbnails/a.jpg"; echo old-b > "$r/cache/epiphany/thumbnails/b.jpg"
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
before=$(cd "$C/old" && find . -type f ! -path '*/thumbnails/*' | sort | xargs sha256sum | sha256sum)
run "$C"; check "exit 0" "[ $? -eq 0 ]"
check "history copied" "[ \"\$(cat $C/new/data/oculus-web/ephy-history.db)\" = history ]"
check "wal copied" "[ -f $C/new/data/oculus-web/ephy-history.db-wal ]"
check "keyring copied" "[ -f $C/new/data/keyrings/default.keyring ]"
check "config copied" "[ -f $C/new/config/oculus-web/x ]"
check "settings copied" "grep -A3 '^\[com/oculusdesktop/web\]' $C/new/config/glib-2.0/settings/keyfile | grep -q foo=1"
check "search address cleaned" "grep -A3 '^\[com/oculusdesktop/web\]' $C/new/config/glib-2.0/settings/keyfile | grep -q \"q=%s'\$\""
check "web app settings moved" "grep -q '^\[com/oculusdesktop/web/web-apps/$NEW.WebApp_abc123/webapp\]' $C/new/config/glib-2.0/settings/keyfile"
check "only previews copied from the cache" "[ \"\$(ls $C/new/cache/oculus-web)\" = thumbnails ]"
check "previews copied" "[ \"\$(cat $C/new/cache/oculus-web/thumbnails/a.jpg)\" = old-a ] && [ -f $C/new/cache/oculus-web/thumbnails/b.jpg ]"
check "previews marker written" "[ -f $C/new/data/oculus-web/.oculus-thumbnails ]"
check "marker written" "[ -f $C/new/data/oculus-web/.oculus-migrated ]"
check "web app dir renamed" "[ -d $C/new/data/$NEW.WebApp_abc123 ] && [ ! -e $C/new/data/$OLD.WebApp_abc123 ]"
check "web app config renamed" "[ -d $C/new/config/$NEW.WebApp_abc123 ]"
check "launcher renamed and rewritten" "grep -q \"command=oculus-web $NEW \" $C/new/data/$NEW.WebApp_abc123/$NEW.WebApp_abc123.desktop && ! grep -q $OLD $C/new/data/$NEW.WebApp_abc123/$NEW.WebApp_abc123.desktop"
check "window class rewritten" "grep -q StartupWMClass=$NEW.WebApp_abc123 $C/new/data/$NEW.WebApp_abc123/$NEW.WebApp_abc123.desktop"
check "old folder untouched but for previews" "[ \"\$(cd $C/old && find . -type f | sort | xargs sha256sum | sha256sum)\" = \"$before\" ]"
check "old previews deleted" "[ ! -e $C/old/cache/epiphany/thumbnails ]"
check "no staging left" "[ ! -e $C/new/data/.oculus-migrate-staging ]"

# 2. Running again changes nothing
snap=$(cd "$C/new" && find . -type f | sort | xargs sha256sum | sha256sum)
run "$C"; check "second run: exit 0" "[ $? -eq 0 ]"
check "second run: nothing changes" "[ \"\$(cd $C/new && find . -type f | sort | xargs sha256sum | sha256sum)\" = \"$snap\" ]"

# 3. A profile that is already there is never overwritten
C=$T/two; mkdir -p "$C/new/data/oculus-web" "$C/new/config" "$C/new/cache"; mkold "$C/old"
echo mine > "$C/new/data/oculus-web/ephy-history.db"; mkdir -p "$C/new/data/$OLD.WebApp_zzz"  # moved here by Flatpak with the old data
run "$C"
check "existing history kept" "[ \"\$(cat $C/new/data/oculus-web/ephy-history.db)\" = mine ]"
check "existing: keyring not copied" "[ ! -e $C/new/data/keyrings ]"
check "existing: marker says so" "grep -q 'existing profile' $C/new/data/oculus-web/.oculus-migrated"
check "existing: web apps still renamed" "[ -d $C/new/data/$NEW.WebApp_zzz ] && [ ! -e $C/new/data/$OLD.WebApp_zzz ]"

# 4. Nothing to migrate: no marker, no error
C=$T/three; mkdir -p "$C/new/data" "$C/new/config" "$C/new/cache" "$C/old"
run "$C"; check "no old data: exit 0" "[ $? -eq 0 ]"
check "no old data: no marker" "[ ! -e $C/new/data/oculus-web/.oculus-migrated ]"

# 5. A new app that started once and made an empty-ish profile folder: kept as a backup, not lost
C=$T/four; mkdir -p "$C/new/data/oculus-web" "$C/new/config" "$C/new/cache"; mkold "$C/old"
echo fresh > "$C/new/data/oculus-web/something"
run "$C"
check "fresh folder kept as backup" "[ -f $C/new/data/oculus-web.before-migration/something ]"
check "history copied over it" "[ -f $C/new/data/oculus-web/ephy-history.db ]"

# 6. Oculus Web 51.2 in place: its data under the old name, already migrated once from GNOME Web
C=$T/five; mkdir -p "$C/new/data/epiphany" "$C/new/config/epiphany" "$C/new/config/glib-2.0/settings" "$C/new/cache" "$C/new/data/$NEW.WebApp_q"; mkold "$C/old"
echo mine > "$C/new/data/epiphany/ephy-history.db"; echo "copied from GNOME Web" > "$C/new/data/epiphany/.oculus-migrated"
echo cfg > "$C/new/config/epiphany/x"
printf '[org/gnome/epiphany/web]\nzoom=2\nkept=old\n[org/gnome/epiphany/web-apps/%s.WebApp_q/webapp]\nsystem=true\n[com/oculusdesktop/web/web]\nkept=new\n' $NEW > "$C/new/config/glib-2.0/settings/keyfile"
run "$C"; check "51.2: exit 0" "[ $? -eq 0 ]"
K=$C/new/config/glib-2.0/settings/keyfile
check "51.2: own history carried, not GNOME Web's" "[ \"\$(cat $C/new/data/oculus-web/ephy-history.db)\" = mine ]"
check "51.2: config carried" "[ -f $C/new/config/oculus-web/x ]"
check "51.2: old data kept" "[ -f $C/new/data/epiphany/ephy-history.db ] && [ -f $C/new/config/epiphany/x ]"
check "51.2: settings moved" "grep -A4 '^\[com/oculusdesktop/web/web\]' $K | grep -q zoom=2"
check "51.2: newer setting wins" "grep -A4 '^\[com/oculusdesktop/web/web\]' $K | grep -q kept=new"
check "51.2: web app settings moved" "grep -q '^\[com/oculusdesktop/web/web-apps/$NEW.WebApp_q/webapp\]' $K"
check "51.2: GNOME Web keyring not copied" "[ ! -e $C/new/data/keyrings ]"
check "51.2: marker written" "[ -f $C/new/data/oculus-web/.oculus-migrated ]"
snap=$(cd "$C/new" && find . -type f | sort | xargs sha256sum | sha256sum)
run "$C"; check "51.2: second run changes nothing" "[ \"\$(cd $C/new && find . -type f | sort | xargs sha256sum | sha256sum)\" = \"$snap\" ]"

# 7. Only settings to carry over (no profile anywhere)
C=$T/six; mkdir -p "$C/new/data" "$C/new/config/glib-2.0/settings" "$C/new/cache" "$C/old"
printf '[org/gnome/epiphany]\nfoo=3\n' > "$C/new/config/glib-2.0/settings/keyfile"
run "$C"
check "settings only: moved" "grep -q '^\[com/oculusdesktop/web\]' $C/new/config/glib-2.0/settings/keyfile"
check "settings only: marker written" "[ -f $C/new/data/oculus-web/.oculus-migrated ]"

# 8. A profile moved before previews were carried: they still come, newer ones stay, an earlier Oculus Web's win
C=$T/seven; mkdir -p "$C/new/data/oculus-web" "$C/new/config" "$C/new/cache/oculus-web/thumbnails" "$C/new/cache/epiphany/thumbnails"; mkold "$C/old"
echo mine > "$C/new/data/oculus-web/ephy-history.db"; echo done > "$C/new/data/oculus-web/.oculus-migrated"
echo new-a > "$C/new/cache/oculus-web/thumbnails/a.jpg"; echo own-b > "$C/new/cache/epiphany/thumbnails/b.jpg"
echo old-c > "$C/old/cache/epiphany/thumbnails/c.jpg"
run "$C"
P=$C/new/cache/oculus-web/thumbnails
check "moved profile: newer preview kept" "[ \"\$(cat $P/a.jpg)\" = new-a ]"
check "moved profile: own earlier preview wins" "[ \"\$(cat $P/b.jpg)\" = own-b ]"
check "moved profile: missing preview copied" "[ \"\$(cat $P/c.jpg)\" = old-c ]"
check "moved profile: both old preview folders deleted" "[ ! -e $C/new/cache/epiphany/thumbnails ] && [ ! -e $C/old/cache/epiphany/thumbnails ]"
rm "$P/c.jpg"; run "$C"
check "previews are copied once only" "[ ! -e $P/c.jpg ]"

exit $fail
