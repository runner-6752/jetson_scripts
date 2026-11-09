#!/bin/bash
#
# install-jetpack-keep-bsp.sh
#
# Install JetPack components on a Jetson device WITHOUT letting APT drag the
# board support package (kernel, device tree, bootloader) to a newer L4T patch
# release.
#
# Why this is needed
# ------------------
# The Jetson APT repository publishes every patch release of an L4T minor line
# into a single suite - e.g. both L4T 39.2.0 and 39.2.1 live in "r39.2".
# "nvidia-jetpack" depends on the BSP through a loose range
# (nvidia-l4t-gstreamer >> 39.2-0, << 39.3-0), so APT picks the newest build in
# the suite. The BSP packages then pin each other with exact "=" build stamps,
# which forces the whole BSP - including nvidia-l4t-kernel, -kernel-dtbs and
# -bootloader - to move in lockstep. On a custom carrier board with a customised
# kernel and device tree that silently replaces the boot chain.
#
# What this script does
# ---------------------
#  1. Reads the L4T build that is ALREADY installed on this device.
#  2. Generates an APT preferences file making that exact build the candidate
#     for every nvidia-l4t-* package, plus a consistent pin closure for the
#     JetPack release being installed.
#  3. Simulates the install and ABORTS if any boot-chain package would be
#     touched. This guard - not the pin - is the actual guarantee.
#  4. Only then performs the install, and verifies afterwards that no
#     boot-chain package changed version.
#
# Usage
# -----
#   sudo ./install-jetpack-keep-bsp.sh [options]
#
#   --dry-run                Write the pin file, simulate, report. No install.
#   --jetpack-version VER    Install a specific nvidia-jetpack version,
#                            e.g. 7.2-b187. Default: the JetPack release that
#                            shipped with the L4T build already on the device,
#                            so no package drifts into a later JetPack series.
#   --list-versions          List the nvidia-jetpack versions the repo offers.
#   --compute-only           Install the component packages individually -
#                            CUDA / cuDNN / TensorRT / OpenCV / VPI / CUPVA /
#                            container / Nsight - instead of the nvidia-jetpack
#                            metapackage. Skips GStreamer and the Jetson
#                            Multimedia API, and leaves no JetPack version
#                            record in dpkg.
#   --allow-downgrade        Permit downgrading the JetPack packages when the
#                            device already has a newer JetPack series than the
#                            one matching its BSP. The BSP pin is never raised,
#                            so the kernel / device tree / bootloader still
#                            cannot be downgraded by this script.
#   --undo                   Remove the pin file written by this script.
#   -h, --help               Show this help.
#

set -euo pipefail

eval "$(apt-config shell PIN_DIR Dir::Etc::preferencesparts/d LISTS_DIR Dir::State::lists/d)"
: "${PIN_DIR:=/etc/apt/preferences.d/}"
: "${LISTS_DIR:=/var/lib/apt/lists/}"
PIN_FILE="${PIN_DIR}00-l4t-bsp-lock.pref"

PIN_PRIORITY=900

# L4T release -> JetPack upstream series.
#
# The apt metadata does NOT record which JetPack release pairs with which L4T
# patch release, and the numbering is not parallel across generations (L4T
# 36.4.3 shipped with JetPack 6.2, not "6.1.3"), so this cannot be computed -
# it has to be stated. Entries come from the release notes.
#
# The script picks the NEWEST published build within the matching series, so a
# rebuild (7.2-b184 -> 7.2-b187) is picked up without editing this table.
#
# An L4T release that is not listed makes the script stop and ask, rather than
# silently installing a pairing that has never shipped.
L4T_TO_JETPACK_SERIES="
39.2.0=7.2
39.2.1=7.2.1
"

# Look up the JetPack series for an L4T build stamp such as 39.2.0-20260601141651.
jetpack_series_for() {
    local rel="${1%%-*}"
    printf '%s\n' "$L4T_TO_JETPACK_SERIES" | awk -F= -v r="$rel" '$1==r {print $2; exit}'
}

# Packages that must never appear in the transaction. If APT wants to touch any
# of these, the customised kernel / device tree / bootloader is at risk.
BOOT_CHAIN_RE='nvidia-l4t-(kernel|kernel-[a-z-]+|display-kernel|bootloader|bootloader-utils|initrd|extlinux|firmware|firmware-[a-z-]+|optee)'

JETPACK_META=(nvidia-jetpack)

COMPUTE_PKGS=(
    nvidia-cuda-dev
    nvidia-cudnn-dev
    nvidia-tensorrt-dev
    nvidia-opencv-dev
    nvidia-vpi-dev
    nvidia-cupva
    nvidia-container
    nvidia-nsight-systems
)

DRY_RUN=0
COMPUTE_ONLY=0
WANT_JETPACK=""
DO_UNDO=0
LIST_ONLY=0
ALLOW_DOWNGRADE=0
APT_EXTRA=()

die()  { printf '\nERROR: %s\n' "$*" >&2; exit 1; }
info() { printf '==> %s\n' "$*"; }
warn() { printf 'WARNING: %s\n' "$*" >&2; }

usage() {
    sed -n '3,/^set -euo pipefail$/p' "$0" | sed 's/^#\{0,1\} \{0,1\}//' | sed '$d'
    exit 0
}

while [ $# -gt 0 ]; do
    case "$1" in
        --dry-run)         DRY_RUN=1 ;;
        --compute-only)    COMPUTE_ONLY=1 ;;
        --jetpack-version) shift; [ $# -gt 0 ] || die "--jetpack-version needs a value"; WANT_JETPACK="$1" ;;
        --list-versions)   LIST_ONLY=1 ;;
        --allow-downgrade) ALLOW_DOWNGRADE=1 ;;
        --undo)            DO_UNDO=1 ;;
        -h|--help)         usage ;;
        *)                 die "unknown option: $1 (try --help)" ;;
    esac
    shift
done

[ "$(id -u)" -eq 0 ] || die "must be run as root (use sudo)"
command -v python3 >/dev/null 2>&1 || die "python3 is required but not installed"

if [ "$DO_UNDO" -eq 1 ]; then
    if [ -f "$PIN_FILE" ]; then
        rm -f "$PIN_FILE"
        info "removed $PIN_FILE"
        info "APT will offer the newest packages in the suite again."
    else
        info "$PIN_FILE is not present, nothing to undo."
    fi
    exit 0
fi

BSP_VER="$(dpkg-query -W -f='${Version}' nvidia-l4t-core 2>/dev/null || true)"
[ -n "$BSP_VER" ] || die "nvidia-l4t-core is not installed - this does not look like a Jetson L4T rootfs"
case "$BSP_VER" in
    *-*) : ;;
    *)   die "unexpected nvidia-l4t-core version format: $BSP_VER" ;;
esac

info "installed L4T build : $BSP_VER"
[ -r /etc/nv_tegra_release ] && info "nv_tegra_release    : $(head -1 /etc/nv_tegra_release)"

info "refreshing APT metadata"
apt-get update -qq

mapfile -t LIST_FILES < <(find "$LISTS_DIR" -maxdepth 1 -type f -name '*nvidia*_Packages*' 2>/dev/null | sort)
[ "${#LIST_FILES[@]}" -gt 0 ] || die "no NVIDIA repository package lists under $LISTS_DIR.
       Is /etc/apt/sources.list.d/nvidia-l4t-apt-source.list present?"
info "repository lists    : ${#LIST_FILES[@]} file(s)"

if ! grep -qhF "Version: $BSP_VER" "${LIST_FILES[@]}"; then
    die "L4T build $BSP_VER is no longer published in the configured repository.
       The packages this device was flashed with have been removed from the
       suite, so they cannot be reinstalled from APT. Options:
         - re-flash with a BSP whose packages are still published, or
         - install JetPack components from a local mirror of the original build."
fi

# "=" deps pin that exact version; ">=" deps pin the lowest satisfying version
# (the build from the same release). Without the second rule the metapackages
# conflict with their own components.
generate_pins() {
    local jetpack_ver="$1" out="$2" jp_prio="$PIN_PRIORITY"
    # >1000 is what APT requires to accept a downgrade. It is applied ONLY to the
    # JetPack packages; the nvidia-l4t-* stanza stays at 900 so the BSP can never
    # be downgraded by this script.
    [ "$ALLOW_DOWNGRADE" -eq 1 ] && jp_prio=1001
    JETPACK_VER="$jetpack_ver" BSP_VER="$BSP_VER" PIN_PRIORITY="$PIN_PRIORITY" \
    JETPACK_PIN_PRIORITY="$jp_prio" \
        python3 "$PYGEN" "${LIST_FILES[@]}" > "$out"
}

PYGEN="$(mktemp)"
TMPPIN="$(mktemp)"
PIN_BACKUP="$(mktemp)"
PIN_EXISTED=0
[ -f "$PIN_FILE" ] && { cp -p "$PIN_FILE" "$PIN_BACKUP"; PIN_EXISTED=1; }
COMMITTED=0

cleanup() {
    if [ "$COMMITTED" -eq 0 ]; then
        if [ "$PIN_EXISTED" -eq 1 ]; then
            cp -p "$PIN_BACKUP" "$PIN_FILE" 2>/dev/null || true
        else
            rm -f "$PIN_FILE"
        fi
    fi
    rm -f "$PYGEN" "$TMPPIN" "$PIN_BACKUP"
}
trap cleanup EXIT

cat > "$PYGEN" <<'PYEOF'
import gzip, io, os, re, sys, subprocess, functools

jetpack_ver = os.environ['JETPACK_VER']
bsp_ver     = os.environ['BSP_VER']
prio        = os.environ['PIN_PRIORITY']
jp_prio     = os.environ.get('JETPACK_PIN_PRIORITY', prio)

def read(path):
    if path.endswith('.gz'):
        return gzip.open(path, 'rt', errors='replace').read()
    return io.open(path, 'r', errors='replace').read()

P = {}
for path in sys.argv[1:]:
    for blk in read(path).split('\n\n'):
        if not blk.strip():
            continue
        d, cur = {}, None
        for line in blk.split('\n'):
            if line.startswith(' ') and cur:
                d[cur] += ' ' + line.strip()
            elif ':' in line:
                cur, v = line.split(':', 1)
                d[cur] = v.strip()
        if d.get('Package'):
            P.setdefault(d['Package'], {})[d.get('Version')] = d

if 'nvidia-jetpack' not in P:
    sys.exit('nvidia-jetpack not found in the repository lists')
if jetpack_ver not in P['nvidia-jetpack']:
    sys.exit('nvidia-jetpack %s not published; available: %s'
             % (jetpack_ver, ', '.join(sorted(P['nvidia-jetpack']))))

_cache = {}
def vcmp(a, op, b):
    k = (a, op, b)
    if k not in _cache:
        _cache[k] = subprocess.run(['dpkg', '--compare-versions', a, op, b]).returncode == 0
    return _cache[k]

def ascending(name):
    return sorted(P[name], key=functools.cmp_to_key(
        lambda a, b: -1 if vcmp(a, 'lt', b) else 1))

# Constraint resolution. Exact "=" pins always win over ">=" lower bounds: a
# ">=" edge visited first must not lock in a version that a later "=" edge
# contradicts. Iterate to a fixpoint because deciding a version changes which
# dependency edges are walked next.
exact, lower = {}, {}
exact['nvidia-jetpack'] = jetpack_ver

def decide(name):
    if name in exact:
        return exact[name] if exact[name] in P[name] else None
    bound = lower.get(name)
    if bound is None:
        return None
    cands = [v for v in ascending(name) if vcmp(v, 'ge', bound)]
    return cands[0] if cands else None

for _ in range(200):
    changed = False
    for name in list(exact) + list(lower):
        chosen = decide(name)
        if chosen is None:
            continue
        for alt in (P[name][chosen].get('Depends') or '').split(','):
            first = alt.split('|')[0].strip()
            m = re.match(r'^([\w.+-]+)\s*\(\s*(=|>=)\s*([^)]+)\)', first)
            if not m or m.group(1) not in P:
                continue
            dep, op, ver = m.group(1), m.group(2), m.group(3).strip()
            if op == '=':
                if exact.get(dep) != ver:
                    exact[dep] = ver
                    changed = True
            else:
                cur = lower.get(dep)
                if cur is None or vcmp(ver, 'gt', cur):
                    lower[dep] = ver
                    changed = True
    if not changed:
        break

pins = {}
for name in set(exact) | set(lower):
    chosen = decide(name)
    if chosen is not None:
        pins[name] = chosen

out = [
    '# Generated by install-jetpack-keep-bsp.sh - do not edit by hand.',
    '# Locks the BSP to the build this device was flashed with (%s)' % bsp_ver,
    '# and the JetPack tree to %s.' % jetpack_ver,
    '# Priority %s is deliberately below 1000: it prevents upgrades but cannot' % prio,
    '# force a downgrade. Remove this file to unlock.',
    '',
    # Leading glob matches both "<stamp>" and "<kver>-tegra-<stamp>" versions.
    'Package: nvidia-l4t-*',
    'Pin: version *%s' % bsp_ver,
    'Pin-Priority: %s' % prio,
    '',
]
for name in sorted(pins):
    if name.startswith('nvidia-l4t-'):
        continue                       # already covered by the BSP stanza above
    out += ['Package: %s' % name,
            'Pin: version %s' % pins[name],
            'Pin-Priority: %s' % jp_prio,
            '']
sys.stdout.write('\n'.join(out) + '\n')
sys.stderr.write('    generated %d pin stanzas\n' % (len(pins) + 1))
PYEOF

check_transaction() {
    local sim="$1" label="$2"
    local lines offenders n_bsp

    lines="$(printf '%s\n' "$sim" | grep -E '^(Inst|Remv) ' || true)"
    if [ -z "$lines" ]; then
        # "Nothing to do" is the normal shape when the device already carries a
        # JetPack series newer than the one matching its BSP: the pin cannot make
        # a lower version the candidate, because APT only accepts a downgrade at
        # priority >1000. Say that plainly instead of reporting a parse failure.
        local inst
        inst="$(dpkg-query -W -f='${Version}' nvidia-jetpack 2>/dev/null || true)"
        if printf '%s\n' "$sim" | grep -q 'already the newest version'; then
            if [ -n "$inst" ] && [ "$inst" != "$SELECTED_CANDIDATE" ]; then
                die "$label: this device already has nvidia-jetpack $inst installed, which is
       newer than $SELECTED_CANDIDATE (the release matching L4T ${BSP_VER%%-*}).
       APT will not downgrade at pin priority $PIN_PRIORITY, so nothing was changed.

       To move the JetPack packages down to the matching release, re-run with:
           --allow-downgrade
       That raises the pin priority above 1000 for the JetPack packages only.
       The BSP pin stays at $PIN_PRIORITY, so the kernel, device tree and
       bootloader still cannot be downgraded.

       If you would rather keep $inst, that is a supported-by-dependencies but
       never-shipped-together pairing; re-run with --jetpack-version $inst to
       pin it in place explicitly."
            fi
            info "$label: already installed and nothing to change."
            return 0
        fi
        die "$label: APT produced no parseable transaction. Refusing to continue."
    fi

    offenders="$(printf '%s\n' "$lines" | awk '{print $2}' | grep -xE "$BOOT_CHAIN_RE" || true)"
    if [ -n "$offenders" ]; then
        printf '\n--- full transaction ---\n%s\n------------------------\n' "$lines" >&2
        die "$label: APT wants to modify boot-chain packages:
$(printf '%s\n' "$offenders" | sed 's/^/         - /')
       This would replace the kernel, device tree and/or bootloader.
       Aborted: nothing installed, and the pin file has been reverted to how
       it was before this run."
    fi

    n_bsp="$(printf '%s\n' "$lines" | grep -c 'nvidia-l4t-' || true)"
    info "$label: $(printf '%s\n' "$lines" | wc -l) package(s) in transaction, ${n_bsp} BSP, 0 boot-chain"
}

verify_pin_registered() {
    local probe cand_ver
    for probe in nvidia-l4t-core nvidia-l4t-kernel nvidia-l4t-kernel-dtbs; do
        cand_ver="$(apt-cache policy "$probe" 2>/dev/null | awk '/Candidate:/{print $2}')"
        [ -n "$cand_ver" ] && [ "$cand_ver" != "(none)" ] || continue
        case "$cand_ver" in
            *"$BSP_VER") : ;;
            *) die "the pin did not take effect for $probe: candidate is $cand_ver,
       expected a version ending in $BSP_VER. Refusing to continue - the
       BSP would not be protected." ;;
        esac
    done
}

# Emit "pkg=version" for every pinned package that is installed at a different
# version than the pin file specifies. Glob stanzas (nvidia-l4t-*) are skipped:
# the BSP is never moved by this script.
reconcile_list() {
    [ -f "$PIN_FILE" ] || return 0
    awk '
        /^Package:/      { pkg=$2 }
        /^Pin: version/  { ver=$3; if (pkg != "" && pkg !~ /\*/) print pkg, ver; pkg="" }
    ' "$PIN_FILE" | while read -r pkg ver; do
        cur="$(dpkg-query -W -f='${Version}' "$pkg" 2>/dev/null || true)"
        [ -n "$cur" ] || continue
        [ "$cur" = "$ver" ] && continue
        printf '%s=%s\n' "$pkg" "$ver"
    done
}

available_jetpack_versions() {
    apt-cache madison nvidia-jetpack 2>/dev/null | awk -F'|' '{gsub(/ /,"",$2); print $2}'
}

available_jetpack_series() {
    available_jetpack_versions | sed 's/-b[0-9]*$//' | sort -u
}

# Newest published build within a series, e.g. "7.2" -> 7.2-b187 (not 7.2-b184,
# and never 7.2.1-b49 - "7.2.1" is a different series).
newest_in_series() {
    local series="$1"
    available_jetpack_versions | grep -E "^${series}-b[0-9]+$" | sort -V | tail -1
}

JETPACK_SERIES="$(jetpack_series_for "$BSP_VER")"

if [ "$LIST_ONLY" -eq 1 ]; then
    info "nvidia-jetpack versions published in the configured suite:"
    available_jetpack_versions | sed 's/^/    /'
    echo
    if [ -n "$JETPACK_SERIES" ]; then
        info "L4T ${BSP_VER%%-*} pairs with JetPack $JETPACK_SERIES"
        info "-> this script would install $(newest_in_series "$JETPACK_SERIES")"
    else
        info "L4T ${BSP_VER%%-*} is not in this script's release table."
        info "Pass --jetpack-version <ver> to select one explicitly."
    fi
    exit 0
fi

# APT refuses to downgrade in non-interactive mode unless this is passed. It is
# added to the simulation as well, so --dry-run shows the same transaction the
# real run will perform rather than a different one.
[ "$ALLOW_DOWNGRADE" -eq 1 ] && APT_EXTRA=(--allow-downgrades)

if [ "$COMPUTE_ONLY" -eq 1 ]; then
    PKGS=("${COMPUTE_PKGS[@]}")
else
    PKGS=("${JETPACK_META[@]}")
fi

if [ -n "$WANT_JETPACK" ]; then
    CANDIDATES=("$WANT_JETPACK")
    info "JetPack version   : $WANT_JETPACK (explicitly requested)"
elif [ -n "$JETPACK_SERIES" ]; then
    # Release-matched: every JetPack package stays within the series that shipped
    # with this BSP. Nothing is allowed to drift into a later series.
    matched="$(newest_in_series "$JETPACK_SERIES")"
    [ -n "$matched" ] || die "L4T ${BSP_VER%%-*} pairs with JetPack $JETPACK_SERIES, but no
       ${JETPACK_SERIES}-b* build is published in the configured suite.
       Run with --list-versions and pick one with --jetpack-version."
    CANDIDATES=("$matched")
    info "JetPack version   : $matched (matches L4T ${BSP_VER%%-*})"
else
    die "L4T ${BSP_VER%%-*} is not in this script's release table, so the matching
       JetPack release is unknown. Installing the newest available could pair
       your BSP with a JetPack release that has never shipped together.
       Run with --list-versions, then choose with --jetpack-version <ver>.
       Available series: $(available_jetpack_series | tr '\n' ' ')"
fi

SELECTED=""
SELECTED_CANDIDATE=""
SIM=""
for cand in "${CANDIDATES[@]}"; do
    info "evaluating JetPack $cand"
    SELECTED_CANDIDATE="$cand"
    if ! generate_pins "$cand" "$TMPPIN"; then
        warn "  could not build a pin set for $cand, skipping"
        continue
    fi
    install -m 0644 "$TMPPIN" "$PIN_FILE"
    verify_pin_registered

    # ">="-pulled components already installed from a newer series satisfy their
    # bound, so APT would leave them alone; name them explicitly.
    mapfile -t RECONCILE < <(reconcile_list)
    if [ "${#RECONCILE[@]}" -gt 0 ]; then
        info "  ${#RECONCILE[@]} already-installed package(s) differ from the pinned set; including them"
    fi

    rc=0
    SIM="$(apt-get -s install --no-install-recommends "${APT_EXTRA[@]}" "${PKGS[@]}" ${RECONCILE[@]+"${RECONCILE[@]}"} 2>&1)" || rc=$?
    if [ "$rc" -ne 0 ]; then
        warn "  $cand does not resolve against L4T $BSP_VER, trying the next one"
        printf '%s\n' "$SIM" | sed -n '/unmet dependencies/,$p' | head -12 | sed 's/^/      /' >&2
        continue
    fi
    check_transaction "$SIM" "JetPack $cand"
    SELECTED="$cand"
    break
done

if [ -z "$SELECTED" ]; then
    die "no published JetPack version installs cleanly against L4T $BSP_VER without
       moving the BSP. Nothing was installed and the pin file has been reverted.
       Run with --list-versions and report the output to NVIDIA."
fi

info "selected JetPack    : $SELECTED"
info "pin file            : $PIN_FILE"

if [ "$DRY_RUN" -eq 1 ]; then
    echo
    info "--dry-run: pin file written and transaction verified. Planned transaction:"
    printf '%s\n' "$SIM" | grep -E '^(Inst|Remv) ' | sed 's/^/    /'
    echo
    info "Re-run without --dry-run to install, or --undo to remove the pin file."
    COMMITTED=1
    exit 0
fi

boot_state() {
    dpkg-query -W -f='${Package} ${Version}\n' 'nvidia-l4t-*' 2>/dev/null \
        | awk -v re="^$BOOT_CHAIN_RE\$" '$1 ~ re' | sort
}

COMMITTED=1
BEFORE="$(boot_state)"
info "installing: ${PKGS[*]}"
apt-get install -y --no-install-recommends "${APT_EXTRA[@]}" "${PKGS[@]}" ${RECONCILE[@]+"${RECONCILE[@]}"}
AFTER="$(boot_state)"

echo
if [ "$BEFORE" = "$AFTER" ]; then
    info "PASS: no boot-chain package changed version."
else
    warn "boot-chain packages CHANGED - this should not happen, please report:"
    diff <(printf '%s\n' "$BEFORE") <(printf '%s\n' "$AFTER") || true
    exit 1
fi

cat <<EOF

Done. JetPack $SELECTED installed against L4T $BSP_VER.

$PIN_FILE stays in place and keeps future
"apt install" / "apt upgrade" runs from moving the BSP. When you are ready to
move to a newer L4T patch release, remove it first:

    sudo $0 --undo

EOF
