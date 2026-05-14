# Ambiente Interno dos Containers

## Nota Importante

Os benchmarks são executados **DENTRO** dos containers. Este documento descreve o ambiente interno onde os benchmarks rodam.

## Alpine Linux (Imagem Base)

### Docker Container

```bash
NAME="Alpine Linux"
ID=alpine
VERSION_ID=3.19.9
PRETTY_NAME="Alpine Linux v3.19"
HOME_URL="https://alpinelinux.org/"
BUG_REPORT_URL="https://gitlab.alpinelinux.org/alpine/aports/-/issues"

Linux 1eaedb3a5c31 6.12.54-linuxkit #1 SMP Tue Nov  4 21:21:47 UTC 2025 aarch64 Linux
```

### Apple Container

```bash
NAME="Alpine Linux"
ID=alpine
VERSION_ID=3.19.9
PRETTY_NAME="Alpine Linux v3.19"
HOME_URL="https://alpinelinux.org/"
BUG_REPORT_URL="https://gitlab.alpinelinux.org/alpine/aports/-/issues"

Linux 0974ab30-ea51-42f2-9e8e-d72e6b67fe04 6.12.28 #1 SMP Tue May 20 15:19:05 UTC 2025 aarch64 Linux
```

## Ferramentas de Benchmark nos Containers

### sysbench

**Nota:** sysbench é instalado dinamicamente dentro do alpine:3.19 durante execução dos benchmarks.

**Docker (instalado dinamicamente):**
  - sysbench 1.0.20

**Apple Container (instalado dinamicamente):**
  - sysbench 1.0.20

### Nginx

**Docker:**
  - /docker-entrypoint.sh: /docker-entrypoint.d/ is not empty, will attempt to perform configuration
  - /docker-entrypoint.sh: Looking for shell scripts in /docker-entrypoint.d/
  - /docker-entrypoint.sh: Launching /docker-entrypoint.d/10-listen-on-ipv6-by-default.sh
  - 10-listen-on-ipv6-by-default.sh: info: Getting the checksum of /etc/nginx/conf.d/default.conf
  - 10-listen-on-ipv6-by-default.sh: info: Enabled listen on IPv6 in /etc/nginx/conf.d/default.conf
  - /docker-entrypoint.sh: Sourcing /docker-entrypoint.d/15-local-resolvers.envsh
  - /docker-entrypoint.sh: Launching /docker-entrypoint.d/20-envsubst-on-templates.sh
  - /docker-entrypoint.sh: Launching /docker-entrypoint.d/30-tune-worker-processes.sh
  - /docker-entrypoint.sh: Configuration complete; ready for start up
  - nginx version: nginx/1.28.0

**Apple Container:**
  - /docker-entrypoint.sh: /docker-entrypoint.d/ is not empty, will attempt to perform configuration
  - /docker-entrypoint.sh: Looking for shell scripts in /docker-entrypoint.d/
  - /docker-entrypoint.sh: Launching /docker-entrypoint.d/10-listen-on-ipv6-by-default.sh
  - 10-listen-on-ipv6-by-default.sh: info: Getting the checksum of /etc/nginx/conf.d/default.conf
  - 10-listen-on-ipv6-by-default.sh: info: Enabled listen on IPv6 in /etc/nginx/conf.d/default.conf
  - /docker-entrypoint.sh: Sourcing /docker-entrypoint.d/15-local-resolvers.envsh
  - /docker-entrypoint.sh: Launching /docker-entrypoint.d/20-envsubst-on-templates.sh
  - /docker-entrypoint.sh: Launching /docker-entrypoint.d/30-tune-worker-processes.sh
  - /docker-entrypoint.sh: Configuration complete; ready for start up
  - nginx version: nginx/1.28.0

