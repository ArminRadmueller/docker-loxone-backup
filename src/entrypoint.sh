#!/bin/sh

log() {
    printf "\n$(date +%Y-%m-%dT%H:%M:%S%z) | %s\n" "${1}"
}

log_sub() {
    printf "                         | %s\n" "${1}"
}

# Check required params
check() {
    if [ -z "${LOXONE_IP}" ] || [ -z "${LOXONE_USERNAME}" ] || [ -z "${LOXONE_PASSWORD}" ]; then
        log "Required environment variables are missing!"
        log_sub "Please specify LOXONE_IP, LOXONE_USERNAME and LOXONE_PASSWORD."
        exit 1
    fi
}

# Show configuration
config() {
    log "Configuration"
    log_sub ""
    if [ -n "${CRON}" ]; then
        log_sub "CRON: ${CRON}"
    else
        log_sub "INTERVAL: ${INTERVAL}"
    fi
    log_sub "KEEP_DAYS: ${KEEP_DAYS}"
    log_sub "VERBOSE: ${VERBOSE}"
    log_sub "EXCLUDE_DIRS: ${EXCLUDE_DIRS}"
}

# Setup file structure
setup() {
    mkdir -p "/data/current" "/data/archives"
}

# Compose FTP params
# Do not add --skip-noaccess: the Miniserver lists its directories without the
# execute bit (drw-rw-rw-), so lftp would silently skip all of them.
ftp_params() {
    FTP_PARAMS="-a -n -e -P=5 --use-pget-n=1 --use-cache --log=ftp.log"

    if [ "${VERBOSE}" = "true" ]; then
        FTP_PARAMS="${FTP_PARAMS} -vvv"
    fi

    if [ -n "${EXCLUDE_DIRS}" ]; then
        for EXCLUDE_DIR in $(printf "%s" "${EXCLUDE_DIRS}" | sed 's/,/ /g'); do
            rm -rf "/data/current/${EXCLUDE_DIR}"
            FTP_PARAMS="${FTP_PARAMS} -x '${EXCLUDE_DIR}/'"
        done
    fi
}

# Backup and compress files
backup() {
    log "Backup files from Loxone (${LOXONE_IP}) ..."
    if ! lftp "${LOXONE_IP}" -u "${LOXONE_USERNAME},${LOXONE_PASSWORD}" -e "set cmd:fail-exit true; set ssl:verify-certificate false; mirror ${FTP_PARAMS} . current; quit"; then
        log "ERROR: Transfer from Loxone (${LOXONE_IP}) failed, no archive created!"
        return 1
    fi

    FILE_COUNT=$(find current -type f | wc -l)
    if [ "${FILE_COUNT}" -eq 0 ]; then
        log "ERROR: No files received from Loxone (${LOXONE_IP}), no archive created!"
        return 1
    fi

    ARCHIVE="archives/loxone_backup_${LOXONE_IP}_$(date +%Y-%m-%d_%H-%M-%S).tar.gz"
    if ! tar -czf "${ARCHIVE}" "current/"; then
        rm -f "${ARCHIVE}"
        log "ERROR: Creating the archive failed!"
        return 1
    fi

    log "Archived ${FILE_COUNT} file(s) to ${ARCHIVE}"
}

# Cleanup old archives
cleanup() {
    if [ "${KEEP_DAYS}" -gt 0 ]; then
        cd "/data/archives" || exit

        log "Cleanup backups older than ${KEEP_DAYS} day(s) ..."
        find . -mtime "+${KEEP_DAYS}" -print0 | xargs --no-run-if-empty rm
    fi
}

# Run a single backup cycle
run() {
    cd "/data" || exit

    # Keep the existing archives and report unhealthy if the backup failed
    if ! backup; then
        touch /tmp/.failed
        return
    fi

    cleanup

    rm -f /tmp/.failed
    touch /tmp/.health
}

check

ftp_params

# Triggered by cron for a single backup cycle
if [ "${1}" = "run" ]; then
    exec 9>/tmp/run.lock
    if ! flock -n 9; then
        log "Skipping this run, the previous backup is still in progress ..."
        printf "\n"
        exit 0
    fi

    run
    log "Next run according to schedule (${CRON}) ..."
    printf "\n"
    exit 0
fi

log "arminradmueller/loxone-backup ${VERSION}"

config

setup

touch /tmp/.health

if [ -n "${CRON}" ]; then
    mkdir -p /etc/crontabs
    echo "${CRON} /usr/local/bin/entrypoint.sh run >> /proc/1/fd/1 2>&1" >/etc/crontabs/root

    log "Starting cron scheduler ..."
    exec crond -f -L /dev/stdout
else
    while :; do
        run

        next=$(date -d "@$(($(date +%s) + INTERVAL))" +%Y-%m-%dT%H:%M:%S%z)
        log "Next run on ${next} ..."

        sleep "${INTERVAL}"
    done
fi
