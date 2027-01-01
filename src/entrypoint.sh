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

    for EXCLUDE_DIR in $(printf "%s" "${EXCLUDE_DIRS}" | sed 's/,/ /g'); do
        if [ "${EXCLUDE_DIR}" != "prog" ]; then
            rm -rf "/data/current/${EXCLUDE_DIR}"
        fi
    done
}

is_excluded() {
    case ",${EXCLUDE_DIRS}," in
    *",${1},"*) return 0 ;;
    *) return 1 ;;
    esac
}

# Mirror a directory of the Miniserver, additional arguments are mirror options
# The retries are limited because the Miniserver permanently rejects some files
# (451 Failed) and lftp would otherwise retry them for hours.
mirror() {
    SOURCE_DIR="${1}"
    shift
    mkdir -p "current/${SOURCE_DIR}"
    lftp "${LOXONE_IP}" -u "${LOXONE_USERNAME},${LOXONE_PASSWORD}" -e "set cmd:fail-exit true; set ssl:verify-certificate false; set net:timeout 30; set net:max-retries 3; set net:reconnect-interval-base 2; set net:reconnect-interval-multiplier 1; mirror ${FTP_PARAMS} ${*} ${SOURCE_DIR} current/${SOURCE_DIR}; quit"
}

# Mirror a directory unless it is excluded, failures only cause a warning
mirror_optional() {
    if is_excluded "${1}" || is_excluded "${1%%/*}"; then
        return
    fi

    if ! mirror "$@"; then
        log "WARNING: Some files of '${1}' could not be transferred (see messages above)."
    fi
}

# Firmware version as used by Loxone Config, e.g. 17.3.12.11 -> 17031211
firmware_version() {
    wget -q -T 10 -O - "http://${LOXONE_IP}/jdev/cfg/api" 2>/dev/null |
        sed -n "s/.*'version':'\([0-9.]*\)'.*/\1/p" |
        awk -F. 'NF == 4 { printf "%02d%02d%02d%02d", $1, $2, $3, $4 }'
}

# Backup and compress files, the selection corresponds to Loxone Config backups
backup() {
    log "Backup files from Loxone (${LOXONE_IP}) ..."

    # The program directory contains the configuration and must be complete
    ATTEMPT=1
    until mirror prog -X "Default*.Loxone"; do
        if [ "${ATTEMPT}" -ge 3 ]; then
            log "ERROR: Transfer of the configuration from Loxone (${LOXONE_IP}) failed, no archive created!"
            return 1
        fi
        ATTEMPT=$((ATTEMPT + 1))
        log "Transfer of the configuration failed, starting attempt ${ATTEMPT} of 3 ..."
        sleep "${RETRY_DELAY:-30}"
    done

    if [ -z "$(find current/prog -type f)" ]; then
        log "ERROR: No configuration received from Loxone (${LOXONE_IP}), no archive created!"
        return 1
    fi

    mirror_optional sys --no-recursion -I config.xml -I IconLibrary.zip -I log.xml -I Treesort.xml
    mirror_optional sys/custom
    mirror_optional sys/rem
    mirror_optional user
    mirror_optional web
    mirror_optional log
    mirror_optional stats
    # Main firmware image, the other files are updates for extensions and devices
    mirror_optional update --no-recursion -I "*_F2DE2A42CBBE36993AAF9BB8C2582498.upd"

    TIMESTAMP=$(date +%Y%m%d%H%M%S)
    VERSION_SUFFIX=$(firmware_version)
    BACKUP_NAME="Backup_${LOXONE_IP}_${TIMESTAMP}_${VERSION_SUFFIX:-unknown}"
    ARCHIVE="archives/loxone_backup_${LOXONE_IP}_$(date +%Y-%m-%d_%H-%M-%S).tar.gz"

    # Use the directory name of Loxone Config inside the archive
    ln -s current "${BACKUP_NAME}"
    if ! tar -czhf "${ARCHIVE}" "${BACKUP_NAME}"; then
        rm -f "${BACKUP_NAME}" "${ARCHIVE}"
        log "ERROR: Creating the archive failed!"
        return 1
    fi
    rm -f "${BACKUP_NAME}"

    log "Archived $(find current -type f | wc -l) file(s) to ${ARCHIVE}"
}
# Cleanup old archives
cleanup() {
    if [ "${KEEP_DAYS}" -gt 0 ]; then
        cd "/data/archives" || exit

        log "Cleanup backups older than ${KEEP_DAYS} day(s) ..."
        find . -type f -name "loxone_backup_*.tar.gz" -mtime "+${KEEP_DAYS}" -exec rm -f {} +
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
