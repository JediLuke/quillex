#!/usr/bin/env bash
#
# Sample shell script for exercising Quillex highlighting and folding.
# Uses syntect's "Bourne Again Shell (bash)" grammar.
#
# Heredocs, single vs double quoting, parameter expansion, arithmetic,
# case statements, functions and nested conditionals — plenty of token
# variety, and indentation nested four deep for the folding.

set -euo pipefail
IFS=$'\n\t'

readonly SCRIPT_NAME="${0##*/}"
readonly SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
readonly MAX_RETRIES=5
readonly BACKOFF_MS=250
readonly GOLDEN="1.6180339887"

declare -A EXIT_CODES=(
    [ok]=0
    [usage]=64
    [unavailable]=69
    [software]=70
)

declare -a TARGETS=(
    "lib"
    "test"
    "config"
)

usage() {
    cat <<'USAGE'
Usage: sample_shell.sh [-v] [-n COUNT] COMMAND

Commands:
  build     pretend to build the thing
  check     pretend to check the thing
  clean     pretend to clean up

Options:
  -v        verbose; repeat for more noise
  -n COUNT  how many imaginary workers to use
  -h        this message
USAGE
}

log() {
    local level="$1"
    shift

    if [[ "${VERBOSE:-0}" -gt 0 || "$level" != "debug" ]]; then
        printf '[%s] %-5s %s\n' "$(date +%H:%M:%S)" "$level" "$*" >&2
    fi
}

die() {
    local code="${EXIT_CODES[software]}"

    if [[ "$1" =~ ^[0-9]+$ ]]; then
        code="$1"
        shift
    fi

    log "error" "$*"
    exit "$code"
}

retry() {
    local attempt=0
    local delay="$BACKOFF_MS"

    while (( attempt < MAX_RETRIES )); do
        if "$@"; then
            return 0
        else
            local status=$?
            attempt=$(( attempt + 1 ))

            if (( attempt >= MAX_RETRIES )); then
                log "error" "giving up after ${attempt} attempts (last status ${status})"
                return "$status"
            fi

            log "debug" "attempt ${attempt} failed, sleeping ${delay}ms"
            sleep "$(awk "BEGIN { print ${delay} / 1000 }")"
            delay=$(( delay * 2 ))
        fi
    done
}

scan_targets() {
    local root="$1"
    local -i count=0

    for target in "${TARGETS[@]}"; do
        local path="${root}/${target}"

        if [[ -d "$path" ]]; then
            while IFS= read -r -d '' file; do
                case "$file" in
                    *.ex|*.exs)
                        count=$(( count + 1 ))
                        log "debug" "elixir: ${file#"$root"/}"
                        ;;
                    *.erl|*.hrl)
                        count=$(( count + 1 ))
                        log "debug" "erlang: ${file#"$root"/}"
                        ;;
                    *)
                        ;;
                esac
            done < <(find "$path" -type f -print0 2>/dev/null)
        else
            log "warn" "no such directory: ${path}"
        fi
    done

    printf '%d\n' "$count"
}

main() {
    local workers=1
    VERBOSE=0

    while getopts ":vn:h" opt; do
        case "$opt" in
            v) VERBOSE=$(( VERBOSE + 1 )) ;;
            n) workers="$OPTARG" ;;
            h) usage; exit "${EXIT_CODES[ok]}" ;;
            \?) die "${EXIT_CODES[usage]}" "unknown option: -${OPTARG}" ;;
            :) die "${EXIT_CODES[usage]}" "option -${OPTARG} needs a value" ;;
        esac
    done
    shift $(( OPTIND - 1 ))

    local command="${1:-check}"

    case "$command" in
        build|check)
            log "info" "running '${command}' with ${workers} worker(s) in ${SCRIPT_DIR}"
            local found
            found="$(scan_targets "$SCRIPT_DIR")"
            log "info" "found ${found} source file(s); golden ratio is ${GOLDEN}"
            ;;
        clean)
            log "info" "nothing to clean — this script does not actually do anything"
            ;;
        *)
            die "${EXIT_CODES[usage]}" "unknown command: ${command}"
            ;;
    esac
}

main "$@"
