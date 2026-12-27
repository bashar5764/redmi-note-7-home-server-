FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
    arch-test \
    bash \
    bc \
    binfmt-support \
    bison \
    build-essential \
    ca-certificates \
    cpio \
    curl \
    debian-archive-keyring \
    debootstrap \
    dwarves \
    e2fsprogs \
    flex \
    gawk \
    gcc-aarch64-linux-gnu \
    g++-aarch64-linux-gnu \
    git \
    gnupg \
    gzip \
    kmod \
    libelf-dev \
    libncurses-dev \
    libssl-dev \
    lz4 \
    mmdebstrap \
    nodejs \
    npm \
    openssl \
    parted \
    perl \
    python3 \
    python3-minimal \
    python3-yaml \
    qemu-user-static \
    rsync \
    shellcheck \
    squashfs-tools \
    tar \
    u-boot-tools \
    unzip \
    util-linux \
    wget \
    xz-utils \
    zip \
    zstd \
    && rm -rf /var/lib/apt/lists/*

COPY docker/entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh

WORKDIR /workspace
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["bash"]
