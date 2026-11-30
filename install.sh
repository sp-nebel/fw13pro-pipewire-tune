#!/usr/bin/env bash
# Framework Laptop 13 Pro speaker tuning for PipeWire (native filter-chain, no EasyEffects).
# Based on FW13SpeakersV2-Loudness (github.com/stirlingsilver/fw13pro-customizations),
# plus a 90 Hz 24 dB/oct high-pass and a -3 dBFS limiter ceiling for speaker safety.
#
# Usage:
#   ./install.sh                 install (auto-detects speaker output and LSP plugin)
#   ./install.sh --sink NAME     install, using this ALSA sink as the speakers
#   ./install.sh --dry-run       show what would happen, change nothing
#   ./install.sh --force         install even if this isn't a Framework Laptop 13 Pro
#   ./install.sh --uninstall     remove the tuning and restore the plain speaker output
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PW_DST="$HOME/.config/pipewire/pipewire.conf.d/60-fw13-speakers.conf"
WP_DST="$HOME/.config/wireplumber/wireplumber.conf.d/60-fw13-speakers.conf"
PW_TPL="$HERE/templates/pipewire-60-fw13-speakers.conf"
WP_TPL="$HERE/templates/wireplumber-60-fw13-speakers.conf"
TUNED=effect_input.fw13_speakers
TUNED_START_VOL=40%

SINK="" DRY=0 FORCE=0 UNINSTALL=0
while [ $# -gt 0 ]; do
    case "$1" in
        --sink) SINK="${2:?--sink needs a sink name}"; shift 2 ;;
        --dry-run) DRY=1; shift ;;
        --force) FORCE=1; shift ;;
        --uninstall) UNINSTALL=1; shift ;;
        -h|--help) sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "Unknown option: $1 (try --help)" >&2; exit 2 ;;
    esac
done

say()  { printf '\033[1m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[33mWarning:\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[31mError:\033[0m %s\n' "$*" >&2; exit 1; }
run()  { if [ "$DRY" = 1 ]; then echo "    [dry-run] $*"; else "$@"; fi; }

for c in pactl systemctl sed grep; do
    command -v "$c" >/dev/null || die "'$c' not found. Is PipeWire (with pipewire-pulse) installed?"
done

sink_exists() { pactl list short sinks 2>/dev/null | awk '{print $2}' | grep -qx "$1"; }

restart_audio() {
    say "Restarting PipeWire and WirePlumber (audio cuts out for a second)"
    run systemctl --user restart pipewire pipewire-pulse wireplumber
    [ "$DRY" = 1 ] && return 0
    for _ in $(seq 1 20); do pactl info >/dev/null 2>&1 && break; sleep 0.5; done
}

wait_for_sink() {   # wait up to 10 s for a sink to appear
    for _ in $(seq 1 20); do sink_exists "$1" && return 0; sleep 0.5; done
    return 1
}

# ---------------------------------------------------------------- uninstall
if [ "$UNINSTALL" = 1 ]; then
    [ -f "$PW_DST" ] || [ -f "$WP_DST" ] || die "Nothing to uninstall (no 60-fw13-speakers.conf files found)."
    RAW="$(grep -oE 'alsa_output[^"]+' "$PW_DST" 2>/dev/null | head -1 || true)"
    say "Removing tuning config files"
    run rm -f "$PW_DST" "$WP_DST"
    restart_audio
    if [ -n "$RAW" ] && [ "$DRY" = 0 ] && wait_for_sink "$RAW"; then
        # The plain output was kept at 100% under the tuned one; bring it back to a sane level.
        pactl set-sink-volume "$RAW" "$TUNED_START_VOL"
        say "Set $RAW to $TUNED_START_VOL so it isn't suddenly at full volume"
    fi
    if [ "$DRY" = 1 ]; then say "Dry run finished; nothing was changed."; else say "Done. Speakers are back to stock."; fi
    exit 0
fi

# ---------------------------------------------------------------- checks
[ -f "$PW_TPL" ] && [ -f "$WP_TPL" ] || die "Templates missing; run this script from inside the package folder."

if command -v wireplumber >/dev/null; then
    WPV="$(wireplumber --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1 || true)"
    case "$WPV" in
        0.[0-4].*) die "WirePlumber $WPV is too old; 0.5 or newer is needed." ;;
        "") warn "Couldn't read the WirePlumber version; continuing." ;;
    esac
fi

PRODUCT="$(cat /sys/class/dmi/id/product_name 2>/dev/null || echo unknown)"
case "$PRODUCT" in
    *"Laptop 13 Pro"*) ;;
    *) if [ "$FORCE" = 1 ]; then
           warn "This is '$PRODUCT', not a Framework Laptop 13 Pro. Installing anyway (--force)."
       else
           die "This is '$PRODUCT', not a Framework Laptop 13 Pro. The tuning is made for those speakers and may sound wrong or strain others. Use --force to install anyway."
       fi ;;
esac

# LSP plugins (LADSPA build)
PLUGIN=""
IFS=: read -ra extra <<< "${LADSPA_PATH:-}"
for d in "${extra[@]}" /usr/lib64/ladspa /usr/lib/ladspa /usr/lib/x86_64-linux-gnu/ladspa \
         /usr/lib/aarch64-linux-gnu/ladspa /usr/local/lib64/ladspa /usr/local/lib/ladspa; do
    [ -n "$d" ] && [ -f "$d/lsp-plugins-ladspa.so" ] && { PLUGIN="$d/lsp-plugins-ladspa.so"; break; }
done
if [ -z "$PLUGIN" ]; then
    . /etc/os-release 2>/dev/null || true
    case "${ID:-} ${ID_LIKE:-}" in
        *fedora*|*rhel*) hint="sudo dnf install lsp-plugins-ladspa" ;;
        *arch*)          hint="sudo pacman -S lsp-plugins-ladspa" ;;
        *debian*|*ubuntu*) hint="sudo apt install lsp-plugins-ladspa" ;;
        *suse*)          hint="sudo zypper install lsp-plugins-ladspa" ;;
        *)               hint="install the LSP plugins in LADSPA format from your package manager" ;;
    esac
    die "LSP plugins (LADSPA) not found. Install them first:  $hint"
fi
say "LSP plugin: $PLUGIN"

# Speaker output
if [ -z "$SINK" ]; then
    mapfile -t cands < <(pactl list short sinks | awk '{print $2}' | grep -E '^alsa_output\.pci-' | grep -viE 'hdmi|displayport' || true)
    case "${#cands[@]}" in
        0) die "No built-in (PCI) speaker output found. Run 'pactl list short sinks' and pass one with --sink NAME." ;;
        1) SINK="${cands[0]}" ;;
        *) echo "Several built-in outputs found:"
           for i in "${!cands[@]}"; do echo "  $((i+1))) ${cands[$i]}"; done
           [ -t 0 ] || die "Not interactive; pass the speakers with --sink NAME."
           read -rp "Which one is the speakers? [1-${#cands[@]}] " n
           [[ "$n" =~ ^[0-9]+$ ]] && [ "$n" -ge 1 ] && [ "$n" -le "${#cands[@]}" ] || die "Invalid choice."
           SINK="${cands[$((n-1))]}" ;;
    esac
fi
sink_exists "$SINK" || die "Sink '$SINK' doesn't exist. Check 'pactl list short sinks'."
say "Speaker output: $SINK"

# ---------------------------------------------------------------- install
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
sed -e "s|@SPEAKER_SINK@|$SINK|g" -e "s|@LSP_PLUGIN@|$PLUGIN|g" "$PW_TPL" > "$tmp/pw.conf"
sed -e "s|@SPEAKER_SINK@|$SINK|g" "$WP_TPL" > "$tmp/wp.conf"
! grep -q '@[A-Z_]*@' "$tmp/pw.conf" "$tmp/wp.conf" || die "Template substitution failed."

FRESH=1; sink_exists "$TUNED" && FRESH=0
changed=0
for pair in "$tmp/pw.conf:$PW_DST" "$tmp/wp.conf:$WP_DST"; do
    src="${pair%%:*}"; dst="${pair#*:}"
    if [ -f "$dst" ] && cmp -s "$src" "$dst"; then
        say "Up to date: $dst"
        continue
    fi
    changed=1
    run mkdir -p "$(dirname "$dst")"
    if [ -f "$dst" ]; then
        bak="$dst.bak.$(date +%Y%m%d-%H%M%S)"
        say "Backing up existing $dst -> $bak"
        run mv "$dst" "$bak"
    fi
    say "Writing $dst"
    run install -m 644 "$src" "$dst"
done

if [ "$changed" = 1 ]; then
    restart_audio
else
    say "Nothing changed; skipping the audio restart."
fi

[ "$DRY" = 1 ] && { say "Dry run finished; nothing was changed."; exit 0; }

wait_for_sink "$TUNED" || die "The tuned output didn't appear. Check: journalctl --user -u pipewire -b | grep -iE 'filter-chain|ladspa|error'"

if [ "$FRESH" = 1 ]; then
    # Tuned output first, so nothing plays at full volume in between.
    pactl set-sink-volume "$TUNED" "$TUNED_START_VOL"
    pactl set-sink-volume "$SINK" 100%
    say "Volumes: Laptop Speakers (tuned) $TUNED_START_VOL, plain speaker output 100% (leave that one at 100%)"
fi

linked=0
pw-link -l 2>/dev/null | grep -A1 '^effect_output.fw13_speakers' | grep -q "$SINK" && linked=1
[ "$linked" = 1 ] || warn "The tuned output exists but isn't linked to $SINK yet. It links when audio plays; if not, see the README."

say "Installed. Default output: $(pactl get-default-sink)"
[ "$(pactl get-default-sink)" = "$TUNED" ] || \
    echo "    (Another output is currently the default. Pick 'Laptop Speakers (tuned)' in your sound settings to use it.)"
echo "    Always choose 'Laptop Speakers (tuned)', not 'Built-in Audio', and control volume there."
