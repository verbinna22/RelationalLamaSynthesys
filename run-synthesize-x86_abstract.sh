#!/usr/bin/env bash
set -euo pipefail

project_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
dump_dir=${1:-"$project_root/instruction-states-abstract"}
synth_timeout=${SYNTH_TIMEOUT:-1200s}

if (( $# > 1 )) || [[ ! -d "$dump_dir" ]]; then
    printf 'Usage: %s [DUMP_DIR]\n' "${0##*/}" >&2
    exit 2
fi
command -v timeout >/dev/null || { echo 'Required command not found: timeout' >&2; exit 2; }
if ! command -v ocamlfind >/dev/null; then
    eval "$(opam env --switch=ocanren-fresh --set-switch --shell=sh)"
fi
make -C "$project_root/ocaml" RunSynthesizeX86_abstract

shopt -s nullglob
passed_count=0
failed_count=0
for dump_path in "$dump_dir"/*.txt; do
    [[ -s "$dump_path" ]] || continue
    printf 'RUN %s\n' "$dump_path"
    if timeout -- "$synth_timeout" "$project_root/ocaml/RunSynthesizeX86_abstract" "$dump_path"; then
        printf 'PASS %s\n' "$dump_path"
        passed_count=$((passed_count + 1))
    else
        status=$?
        printf 'FAIL %s: exit status %s\n' "$dump_path" "$status" >&2
        failed_count=$((failed_count + 1))
    fi
done
printf 'TOTAL: PASS %s, FAIL %s\n' "$passed_count" "$failed_count"
(( failed_count == 0 ))
