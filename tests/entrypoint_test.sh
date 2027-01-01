#!/bin/sh
# Runs inside the image and replaces lftp with a stub. Usage:
# docker run --rm -v "$PWD/tests:/tests:ro" --entrypoint sh IMAGE /tests/entrypoint_test.sh
set -u

STUB_DIR=$(mktemp -d)
cat >"${STUB_DIR}/lftp" <<'STUB'
#!/bin/sh
case "$*" in
*--skip-noaccess*) exit 0 ;; # the Miniserver directories would be skipped
esac
case "${STUB_MODE}" in
success) mkdir -p current/prog && echo data >current/prog/test.Loxone ;;
empty) exit 0 ;;
partial) case "$*" in
    *"prog current/prog;"*) mkdir -p current/prog && echo data >current/prog/test.Loxone ;;
    *) exit 1 ;;
    esac ;;
retry)
    if [ ! -f /tmp/first_attempt ]; then touch /tmp/first_attempt; exit 1; fi
    mkdir -p current/prog && echo data >current/prog/test.Loxone
    ;;
failure) exit 1 ;;
esac
STUB
chmod +x "${STUB_DIR}/lftp"

export PATH="${STUB_DIR}:${PATH}"
export LOXONE_IP=192.0.2.1 LOXONE_USERNAME=test LOXONE_PASSWORD=test RETRY_DELAY=0
ENTRYPOINT="${ENTRYPOINT:-/usr/local/bin/entrypoint.sh}"
RESULT=0

run_case() {
    MODE="${1}" EXPECTED_ARCHIVES="${2}" EXPECTED_STATE="${3}" EXPECTED_CONTENT="${4}"
    rm -rf /data/current /data/archives /tmp/.failed /tmp/.health /tmp/first_attempt
    mkdir -p /data/current /data/archives
    STUB_MODE="${MODE}" sh "${ENTRYPOINT}" run >/dev/null 2>&1

    ARCHIVES=$(find /data/archives -name "*.tar.gz" | wc -l)
    CONTENT=missing
    if tar -tzf /data/archives/*.tar.gz 2>/dev/null | grep -q test.Loxone; then CONTENT=present; fi
    STATE=healthy
    if [ -f /tmp/.failed ]; then STATE=failed; fi

    if [ "${ARCHIVES}" -eq "${EXPECTED_ARCHIVES}" ] && [ "${STATE}" = "${EXPECTED_STATE}" ] && [ "${CONTENT}" = "${EXPECTED_CONTENT}" ]; then
        echo "ok: ${MODE}"
    else
        echo "FAILED: ${MODE} (archives=${ARCHIVES}, state=${STATE}, content=${CONTENT})"
        RESULT=1
    fi
}

run_case success 1 healthy present
run_case partial 1 healthy present
run_case retry 1 healthy present
run_case empty 0 failed missing
run_case failure 0 failed missing

# All expired archives must be removed, not only the first one
rm -rf /data/current /data/archives
mkdir -p /data/current /data/archives
for DAY in 01 02 03; do
    touch -d "2020-01-${DAY} 00:00:00" "/data/archives/loxone_backup_192.0.2.1_2020-01-${DAY}_00-00-00.tar.gz"
done
STUB_MODE=success KEEP_DAYS=14 sh "${ENTRYPOINT}" run >/dev/null 2>&1
ARCHIVES=$(find /data/archives -name "*.tar.gz" | wc -l)
if [ "${ARCHIVES}" -eq 1 ]; then
    echo "ok: cleanup"
else
    echo "FAILED: cleanup (archives=${ARCHIVES})"
    RESULT=1
fi

exit "${RESULT}"
