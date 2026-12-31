Fork of the archived
[jokay/docker-loxone-backup](https://github.com/jokay/docker-loxone-backup)
with a fix for empty backups.

The archives contain the same directories as the backups of Loxone Config. The Miniserver does not provide
`sys/tokens.xml` via FTP, so this file is missing. `prog` is mandatory and cannot be excluded.

# Docker Loxone backup

Multi-platform Docker image for automated [Loxone](https://www.loxone.com/)
backups based on [Alpine Linux](https://www.alpinelinux.org).

## Information

| Service                                                              | Stats                                                                                                                                                                                                                                                                                                                                             |
| -------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| [GitHub](https://github.com/ArminRadmueller/docker-loxone-backup)    | ![Last commit](https://img.shields.io/github/last-commit/ArminRadmueller/docker-loxone-backup.svg?style=flat-square) ![Issues](https://img.shields.io/github/issues-raw/ArminRadmueller/docker-loxone-backup.svg?style=flat-square) ![PR](https://img.shields.io/github/issues-pr-raw/ArminRadmueller/docker-loxone-backup.svg?style=flat-square) |
| [Docker Hub](https://hub.docker.com/r/arminradmueller/loxone-backup) | ![Pulls](https://img.shields.io/docker/pulls/arminradmueller/loxone-backup.svg?style=flat-square) ![Stars](https://img.shields.io/docker/stars/arminradmueller/loxone-backup.svg?style=flat-square)                                                                                                                                               |

## Usage

```sh
docker pull docker.io/arminradmueller/loxone-backup:latest
```

### Supported tags

| Tag       | Description                                                                                                          |
| --------- | -------------------------------------------------------------------------------------------------------------------- |
| latest    | [Latest](https://github.com/ArminRadmueller/docker-loxone-backup/releases/latest) release                            |
| {release} | Specific release version, see available [releases](https://github.com/ArminRadmueller/docker-loxone-backup/releases) |

### Exposed Ports

None

### Volumes

| Directory | Description             |
| --------- | ----------------------- |
| /data     | Location of the backups |

### Configuration

For this Docker image, it's strongly advised to create a **separate user** who
has only the permission **FTP**.

| ENV field       | Req. / Opt.  | Description                                                                                 |
| --------------- | ------------ | ------------------------------------------------------------------------------------------- |
| LOXONE_IP       | **Required** | IP or url of the Loxone Miniserver.                                                         |
| LOXONE_USERNAME | **Required** | Loxone username.                                                                            |
| LOXONE_PASSWORD | **Required** | Loxone password.                                                                            |
| INTERVAL        | _Optional_   | Interval of backups. Default is `86400` seconds (24h). Ignored if `CRON` is set.            |
| CRON            | _Optional_   | Cron expression for scheduling backups, e.g. `0 0 * * *`. Overrides `INTERVAL`.             |
| KEEP_DAYS       | _Optional_   | Cleanup of backups older than x days. Default is `30`. Can be disabled by setting `0`.      |
| VERBOSE         | _Optional_   | If `true`, increases the verbosity level. Default is `false`.                               |
| EXCLUDE_DIRS    | _Optional_   | Comma separated list of folders to exclude, e.g. `dir1,dir2`. Default is excluding nothing. |

## Samples

### docker-compose

```yml
services:
  app:
    image: docker.io/arminradmueller/loxone-backup:latest
    volumes:
      - ./data:/data
    environment:
      - TZ=Europe/Zurich
      - LOXONE_IP=192.168.1.10
      - LOXONE_USERNAME={loxone-username}
      - LOXONE_PASSWORD={loxone-password}
    networks:
      - default
```

### docker run

```sh
docker run -d \
  -v $PWD/data:/data \
  -e TZ=Europe/Zurich \
  -e LOXONE_IP=192.168.1.10 \
  -e LOXONE_USERNAME={loxone-username} \
  -e LOXONE_PASSWORD={loxone-password} \
  docker.io/arminradmueller/loxone-backup:latest
```
