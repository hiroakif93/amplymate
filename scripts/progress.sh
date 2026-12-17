progress_start() {
    mkdir -p "${BASE_PATH}/LOGs"
    if [[ "${AMPLYMATE_LOG_MANAGED:-}" != 1 ]]; then
        export AMPLYMATE_LOG_MANAGED=1
        exec bash "${SCRIPT_PATH}/run_logged.sh" "${BASE_PATH}/LOGs/$1" \
            bash -e "${BASH_SOURCE[1]}" "${AMPLYMATE_SCRIPT_ARGS[@]}"
    fi
    printf 'Start---%s | %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$1"
}
progress_done() {
    printf '%sDone---%s | %s | elapsed=%ss\n' "${3-  }" \
        "$(date '+%Y-%m-%d %H:%M:%S')" "$1" "$((SECONDS - $2))"
}
progress_run() {
    local started=$SECONDS status
    "$@"
    status=$?
    if (( status != 0 )); then exit "$status"; fi
    progress_done "$1" "$started"
}
export -f progress_done
