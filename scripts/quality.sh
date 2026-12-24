#!/bin/bash
# Looks for code worth improving, with the tools that .claude/skills/ub-mode asks for.
#
# Usage: scripts/quality.sh crap    functions that are complex and poorly tested, by the last run of scripts/coverage.sh.
#                                   Only a list, never a failure.
#        scripts/quality.sh dry     code that looks alike. Fails if there is any.
set -euo pipefail
cd "$(dirname "$0")/.."

readonly CRAP_LIMIT=10
readonly SIMILARITY_LIMIT=0.8
readonly CRAPPER_COMMIT=fdd0c01387e4211c74b23c2cdd11c06d90883838
readonly DRYER_COMMIT=ad371d460854b937039410d2c3889a4da94a753a
readonly GRAMMAR_SHA256=1d60919dec1fd28dade6cac34ee31c193f8d82e04a5f2a87a2d2f2e9f09f961c
readonly REQUIREMENTS=scripts/quality-requirements.txt
root="$PWD"
tools="$root/.tools/quality"
python="$tools/venv/bin/python"

# Usage: fetch <tool> <commit>
fetch() {
    local source="$tools/$1"
    if [[ "$(git -C "$source" rev-parse HEAD 2>/dev/null)" != "$2" ]]; then
        rm -rf "$source"
        git init --quiet --initial-branch main "$source"
        git -C "$source" fetch --quiet --depth 1 "https://github.com/unclebob/$1.git" "$2"
        git -C "$source" checkout --quiet FETCH_HEAD
    fi
}

# The Python that comes with macOS is too old for the tools.
find_python() {
    local name
    for name in python3.15 python3.14 python3.13 python3.12 python3.11; do
        if command -v "$name"; then return; fi
    done
    echo "This needs Python 3.11 or later, for example from \"brew install python\"." >&2
    return 1
}

install_packages() {
    # The second check notices when Homebrew has removed the Python behind the environment.
    if cmp -s "$REQUIREMENTS" "$tools/venv/installed.txt" && "$python" -c "" 2>/dev/null; then return; fi
    local base
    base="$(find_python)"
    rm -rf "$tools/venv"
    "$base" -m venv "$tools/venv"
    "$python" -m pip install --quiet --disable-pip-version-check --require-hashes --only-binary :all: -r "$REQUIREMENTS"
    cp "$REQUIREMENTS" "$tools/venv/installed.txt"
}

# The language pack downloads the grammar separately, so the hashes in the requirements do not cover it.
install_grammar() {
    "$python" -c 'import tree_sitter_language_pack as pack; pack.download(["swift"])'
    find "$TREE_SITTER_LANGUAGE_PACK_CACHE_DIR" -name libtree_sitter_swift.dylib -exec shasum -a 256 {} + > "$tools/grammar.txt"
    if [[ "$(cut -d ' ' -f 1 "$tools/grammar.txt")" != "$GRAMMAR_SHA256" ]]; then
        rm -rf "$TREE_SITTER_LANGUAGE_PACK_CACHE_DIR"
        echo "The Swift grammar is not the expected file. Not using it." >&2
        return 1
    fi
}

crap() {
    local data="$root/.build/crap"
    if [[ ! -f .build/coverage.json ]]; then
        echo "There is no coverage data. Run \"make crap\", which collects it first." >&2
        return 1
    fi
    # crapper looks for the data in this place only. Without --use-existing-coverage it runs the tests itself, outside
    # the network sandbox.
    mkdir -p "$data/target/coverage/swift"
    cp .build/coverage.json "$data/target/coverage/swift/"
    "$python" -m crapper --root "$data" --use-existing-coverage "$root"/Sources/HAAssistant* \
        | awk -v limit="$CRAP_LIMIT" '
            NR <= 6 { print; next }
            NF { total++ }
            NF && $NF + 0 >= limit { print; found++ }
            END { printf "%d of %d functions have a CRAP score of %d or more\n", found, total, limit }'
}

dry() {
    local report
    report="$("$python" -m dryer --root "$root/.build/dry" --threshold "$SIMILARITY_LIMIT" "$root/Sources" \
        | sed "s|$root/||")"
    echo "$report"
    # dryer reports success whatever it finds. Accept only this answer, so that no other one passes unnoticed.
    if [[ "$report" != "No duplicate candidates found." ]]; then
        echo "FAILED: no two pieces of code may be alike by $SIMILARITY_LIMIT or more." >&2
        return 1
    fi
}

case "${1:-}" in
    crap | dry) ;;
    *) echo "Usage: scripts/quality.sh crap|dry" >&2; exit 2 ;;
esac

mkdir -p "$tools"
# In the environment, so that a new version of the language pack starts without the old grammar.
export TREE_SITTER_LANGUAGE_PACK_CACHE_DIR="$tools/venv/grammars"
export PYTHONPATH="$tools/crapper/src:$tools/dryer/src" PYTHONSAFEPATH=1
fetch crapper "$CRAPPER_COMMIT"
fetch dryer "$DRYER_COMMIT"
install_packages
install_grammar
"$1"
