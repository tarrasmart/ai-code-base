#!/bin/sh
set -eu
root=$1
here=$(dirname "$0")

install -d -m 0755 "$root/etc/profile.d" "$root/usr/local/bin" "$root/opt/tarra/bin" \
  "$root/usr/lib/tarra/proc"

cat > "$root/etc/profile.d/tarra.sh" <<'PROFILE'
case ":$PATH:" in
  *":$HOME/.local/bin:"*) ;;
  *) PATH="$HOME/.local/bin:$PATH" ;;
esac
export PATH
export LANG="${LANG:-C.UTF-8}"
export BROWSER=tarra-open
export NPM_CONFIG_PREFIX="$HOME/.local"
case " ${NODE_OPTIONS:-} " in
  *" --dns-result-order=ipv4first "*) ;;
  *) export NODE_OPTIONS="${NODE_OPTIONS:+$NODE_OPTIONS }--dns-result-order=ipv4first" ;;
esac
PROFILE
chmod 0644 "$root/etc/profile.d/tarra.sh"

printf 'precedence ::ffff:0:0/96  100\n' > "$root/etc/gai.conf"
chmod 0644 "$root/etc/gai.conf"

cat > "$root/usr/local/bin/sudo" <<'SUDO'
#!/bin/sh
exec /usr/local/bin/tarra-hook sudo -- "$@"
SUDO
chmod 0755 "$root/usr/local/bin/sudo"

for h in hook mcp open; do
  ln -sf "/opt/tarra/bin/libtarra_$h.so" "$root/usr/local/bin/tarra-$h"
done

cat > "$root/etc/gitconfig" <<'GITCONFIG'
[core]
	createObject = rename
GITCONFIG
chmod 0644 "$root/etc/gitconfig"

proc="$root/usr/lib/tarra/proc"
(cd "$here/proc" && find . -type f | LC_ALL=C sort) | while IFS= read -r f; do
  install -D -m 0444 "$here/proc/$f" "$proc/$f"
done
