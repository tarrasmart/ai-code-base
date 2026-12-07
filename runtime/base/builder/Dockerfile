ARG BUILDER_IMAGE
FROM ${BUILDER_IMAGE}
ARG SNAPSHOT
RUN printf 'Acquire::Check-Valid-Until "false";\nAcquire::Retries "5";\n' > /etc/apt/apt.conf.d/99snapshot \
 && rm -f /etc/apt/sources.list.d/debian.sources \
 && printf 'deb http://snapshot.debian.org/archive/debian/%s/ trixie main\n' "$SNAPSHOT" > /etc/apt/sources.list \
 && apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      mmdebstrap qemu-user-static arch-test binutils tar gzip coreutils findutils gawk jq \
 && rm -rf /var/lib/apt/lists/*
