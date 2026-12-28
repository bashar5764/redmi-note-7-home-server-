#!/usr/bin/env bash
set -euo pipefail

# Builds the Debian 13 (Trixie) arm64 Headless Home Server rootfs for Xiaomi Redmi Note 7
# (xiaomi-lavender) in 3 clean, resumable stages:
#   --stage base      Bootstrap minimal Debian arm64 base system via mmdebstrap
#   --stage pkgs      Install server packages, Docker CE, Compose v2, Tailscale, firmware-atheros
#   --stage finalize  Install pil-squasher, ath10k-fwencoder, CasaOS, Node 22 + Dockge, kernel modules,
#                     overlay/, PR #188 firmware-5.bin patch, initramfs, and pack 4K-ext4 image
#   --stage all       Run all stages sequentially (default)

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

STAGE="all"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --stage) STAGE="$2"; shift 2 ;;
    -h|--help)
      echo "Usage: $0 [--stage base|pkgs|finalize|all]"
      exit 0
      ;;
    *) die "Unknown argument: $1" ;;
  esac
done

require_cmd mmdebstrap
require_cmd mke2fs
require_cmd e2fsck
require_cmd rsync
require_cmd curl
require_cmd git

KERNEL_OUT="${BUILD_DIR}/kernel-out"
ROOTFS_DIR="${WORK_DIR}/rootfs"
CACHE_DIR="${WORK_DIR}/cache"
OUT_IMG="${OUT_ROOTFS_IMG}"
NODE_VER="v22.14.0"

[[ -f "${KERNEL_OUT}/kernelrelease" ]] || die "Kernel not built yet. Run scripts/build-kernel.sh first."
KVER="$(cat "${KERNEL_OUT}/kernelrelease")"
[[ -d "${KERNEL_OUT}/modules/lib/modules/${KVER}" ]] || die "Kernel modules missing for ${KVER}"

mkdir -p "${WORK_DIR}" "${CACHE_DIR}" "${OUT_DIR}"

cleanup_mounts() {
  for m in "${ROOTFS_DIR}/dev/pts" "${ROOTFS_DIR}/dev" "${ROOTFS_DIR}/proc" "${ROOTFS_DIR}/sys" "${ROOTFS_DIR}/run"; do
    if mountpoint -q "$m" 2>/dev/null; then
      umount -lf "$m" 2>/dev/null || true
    fi
  done
}
trap cleanup_mounts EXIT

mount_chroot() {
  cp -f /usr/bin/qemu-aarch64-static "${ROOTFS_DIR}/usr/bin/qemu-aarch64-static"
  mountpoint -q "${ROOTFS_DIR}/dev"     || mount --bind /dev "${ROOTFS_DIR}/dev"
  mountpoint -q "${ROOTFS_DIR}/dev/pts" || mount --bind /dev/pts "${ROOTFS_DIR}/dev/pts"
  mountpoint -q "${ROOTFS_DIR}/proc"    || mount -t proc proc "${ROOTFS_DIR}/proc"
  mountpoint -q "${ROOTFS_DIR}/sys"     || mount -t sysfs sysfs "${ROOTFS_DIR}/sys"
  mountpoint -q "${ROOTFS_DIR}/run"     || mount -t tmpfs tmpfs "${ROOTFS_DIR}/run"

  cat > "${ROOTFS_DIR}/usr/sbin/policy-rc.d" <<'EOF'
#!/bin/sh
exit 101
EOF
  chmod 0755 "${ROOTFS_DIR}/usr/sbin/policy-rc.d"
  echo "force-unsafe-io" > "${ROOTFS_DIR}/etc/dpkg/dpkg.cfg.d/00-lavender-build-speed"
}

stage_base() {
  log "=== [Stage 1/3] Bootstrapping minimal Debian ${DEBIAN_SUITE} (arm64) base ==="
  cleanup_mounts
  rm -rf "${ROOTFS_DIR}"
  mkdir -p "${ROOTFS_DIR}"

  mmdebstrap \
    --arch=arm64 \
    --variant=minbase \
    --dpkgopt='force-unsafe-io' \
    --components="main,contrib,non-free-firmware" \
    --include="systemd,systemd-sysv,dbus,udev,kmod,apt-transport-https,ca-certificates,curl,gnupg,locales,tzdata,sudo,openssh-server,iproute2,procps,util-linux" \
    "${DEBIAN_SUITE}" \
    "${ROOTFS_DIR}" \
    "${DEBIAN_MIRROR}"

  cat > "${ROOTFS_DIR}/etc/apt/sources.list" <<EOF
deb ${DEBIAN_MIRROR} ${DEBIAN_SUITE} main contrib non-free-firmware
deb ${DEBIAN_MIRROR} ${DEBIAN_SUITE}-updates main contrib non-free-firmware
deb ${DEBIAN_SECURITY_MIRROR} ${DEBIAN_SUITE}-security main contrib non-free-firmware
EOF
  touch "${ROOTFS_DIR}/.lavender-stage-base"
  log "Stage 1 (base) complete."
}

stage_pkgs() {
  log "=== [Stage 2/3] Installing server packages, Docker CE, Compose v2 & Tailscale ==="
  [[ -f "${ROOTFS_DIR}/.lavender-stage-base" ]] || die "Base stage not completed yet."
  mount_chroot

  if [[ -r /etc/ssl/certs/ca-certificates.crt ]]; then
    cp -f /etc/ssl/certs/ca-certificates.crt "${ROOTFS_DIR}/tmp/builder-ca.crt"
  fi

  chroot "${ROOTFS_DIR}" /usr/bin/env DEBIAN_FRONTEND=noninteractive \
    SSL_CERT_FILE=/tmp/builder-ca.crt CURL_CA_BUNDLE=/tmp/builder-ca.crt \
    bash -euo pipefail -c '
    dpkg --configure -a || true
    install -m 0755 -d /etc/apt/keyrings
    APT_CA_OPT=()
    if [[ -r /tmp/builder-ca.crt ]]; then
      APT_CA_OPT=(-o Acquire::https::CaInfo=/tmp/builder-ca.crt)
    fi

    # Docker official repository (try suite first, fallback to bookworm if needed)
    curl -fsSL https://download.docker.com/linux/debian/gpg -o /etc/apt/keyrings/docker.asc
    chmod a+r /etc/apt/keyrings/docker.asc
    DOCKER_SUITE="'"${DEBIAN_SUITE}"'"
    if ! curl -fsSL "https://download.docker.com/linux/debian/dists/${DOCKER_SUITE}/Release" >/dev/null 2>&1; then
      DOCKER_SUITE="bookworm"
    fi
    echo "deb [arch=arm64 signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/debian ${DOCKER_SUITE} stable" \
      > /etc/apt/sources.list.d/docker.list

    # Tailscale official repository
    TS_SUITE="'"${DEBIAN_SUITE}"'"
    if ! curl -fsSL "https://pkgs.tailscale.com/stable/debian/${TS_SUITE}.noarmor.gpg" -o /etc/apt/keyrings/tailscale-archive-keyring.gpg 2>/dev/null; then
      TS_SUITE="bookworm"
      curl -fsSL "https://pkgs.tailscale.com/stable/debian/${TS_SUITE}.noarmor.gpg" -o /etc/apt/keyrings/tailscale-archive-keyring.gpg
    fi
    chmod a+r /etc/apt/keyrings/tailscale-archive-keyring.gpg
    echo "deb [arch=arm64 signed-by=/etc/apt/keyrings/tailscale-archive-keyring.gpg] https://pkgs.tailscale.com/stable/debian ${TS_SUITE} main" \
      > /etc/apt/sources.list.d/tailscale.list

    apt-get "${APT_CA_OPT[@]}" update
    apt-get "${APT_CA_OPT[@]}" install -y --no-install-recommends \
      initramfs-tools \
      network-manager \
      dnsmasq-base \
      avahi-daemon \
      libnss-mdns \
      iw \
      wireless-regdb \
      firmware-atheros \
      caddy \
      samba \
      samba-common-bin \
      ufw \
      fail2ban \
      restic \
      borgbackup \
      rsync \
      qrencode \
      python3 \
      python3-evdev \
      python3-yaml \
      jq \
      parted \
      e2fsprogs \
      dosfstools \
      exfatprogs \
      f2fs-tools \
      erofs-utils \
      wireguard-tools \
      iptables \
      nftables \
      iputils-ping \
      net-tools \
      htop \
      tmux \
      nano \
      less \
      zstd \
      xz-utils \
      unzip \
      rfkill \
      whiptail \
      bsdextrautils \
      cron \
      docker-ce \
      docker-ce-cli \
      containerd.io \
      docker-buildx-plugin \
      docker-compose-plugin \
      tailscale

    apt-get "${APT_CA_OPT[@]}" install -y --no-install-recommends droid-juicer || true
    rm -f /tmp/builder-ca.crt
  '
  touch "${ROOTFS_DIR}/.lavender-stage-pkgs"
  cleanup_mounts
  log "Stage 2 (pkgs) complete."
}

stage_finalize() {
  log "=== [Stage 3/3] Installing CasaOS, Dockge, Kernel Modules, Overlay & Packing Image ==="
  [[ -f "${ROOTFS_DIR}/.lavender-stage-pkgs" ]] || die "Packages stage not completed yet."
  mount_chroot

  # Build arm64 static pil-squasher and stage community ath10k-fwencoder (PR #188 bits 23-25)
  PIL_BIN="${CACHE_DIR}/pil-squasher-arm64"
  if [[ ! -x "${PIL_BIN}" ]]; then
    log "Cross-compiling static arm64 pil-squasher..."
    PIL_SRC="${CACHE_DIR}/pil-squasher"
    rm -rf "${PIL_SRC}"
    git clone --depth 1 https://github.com/linux-msm/pil-squasher.git "${PIL_SRC}"
    make -C "${PIL_SRC}" CC=aarch64-linux-gnu-gcc LDFLAGS="-static"
    install -Dm755 "${PIL_SRC}/pil-squasher" "${PIL_BIN}"
  fi
  install -Dm755 "${PIL_BIN}" "${ROOTFS_DIR}/usr/local/bin/pil-squasher"

  FWENC_BIN="${CACHE_DIR}/ath10k-fwencoder"
  if [[ ! -x "${FWENC_BIN}" ]]; then
    log "Fetching community ath10k-fwencoder from ${QCA_TOOLS_REPO}..."
    QCA_SRC="${CACHE_DIR}/qca-swiss-army-knife"
    rm -rf "${QCA_SRC}"
    git clone --depth 1 "${QCA_TOOLS_REPO}" "${QCA_SRC}"
    install -Dm755 "${QCA_SRC}/tools/scripts/ath10k/ath10k-fwencoder" "${FWENC_BIN}"
  fi
  install -Dm755 "${FWENC_BIN}" "${ROOTFS_DIR}/usr/local/lib/lavender/ath10k-fwencoder"

  # Install CasaOS v0.4.15 arm64 suite + UI (verified IceWhaleTech release tarballs)
  log "Installing CasaOS ${CASAOS_VERSION} arm64 binaries and Web UI..."
  CASA_CACHE="${CACHE_DIR}/casaos"
  mkdir -p "${CASA_CACHE}"
  CASA_URLS=(
    "https://github.com/IceWhaleTech/CasaOS-Gateway/releases/download/v0.4.8-alpha2/linux-arm64-casaos-gateway-v0.4.8-alpha2.tar.gz"
    "https://github.com/IceWhaleTech/CasaOS-MessageBus/releases/download/v0.4.7-alpha17/linux-arm64-casaos-message-bus-v0.4.7-alpha17.tar.gz"
    "https://github.com/IceWhaleTech/CasaOS-UserService/releases/download/v0.4.8/linux-arm64-casaos-user-service-v0.4.8.tar.gz"
    "https://github.com/IceWhaleTech/CasaOS-LocalStorage/releases/download/v0.4.4/linux-arm64-casaos-local-storage-v0.4.4.tar.gz"
    "https://github.com/IceWhaleTech/CasaOS-AppManagement/releases/download/v0.4.16-alpha1/linux-arm64-casaos-app-management-v0.4.16-alpha1.tar.gz"
    "https://github.com/IceWhaleTech/CasaOS/releases/download/${CASAOS_VERSION}/linux-arm64-casaos-${CASAOS_VERSION}.tar.gz"
    "https://github.com/IceWhaleTech/CasaOS-CLI/releases/download/v0.4.4/linux-arm64-casaos-cli-v0.4.4.tar.gz"
    "https://github.com/IceWhaleTech/CasaOS-UI/releases/download/v0.4.25/linux-all-casaos-v0.4.25.tar.gz"
  )

  CASA_STAGE="$(mktemp -d)"
  for url in "${CASA_URLS[@]}"; do
    fname="$(basename "${url}")"
    if [[ ! -s "${CASA_CACHE}/${fname}" ]]; then
      curl -fsSL --retry 3 "${url}" -o "${CASA_CACHE}/${fname}"
    fi
    tar -xzf "${CASA_CACHE}/${fname}" -C "${CASA_STAGE}"
  done

  if [[ -d "${CASA_STAGE}/build/sysroot" ]]; then
    cp -a "${CASA_STAGE}/build/sysroot/." "${ROOTFS_DIR}/"
  else
    for sub in usr etc var; do
      [[ -d "${CASA_STAGE}/${sub}" ]] && cp -a "${CASA_STAGE}/${sub}" "${ROOTFS_DIR}/"
    done
  fi
  rm -rf "${CASA_STAGE}"

  mkdir -p "${ROOTFS_DIR}/etc/casaos" "${ROOTFS_DIR}/var/lib/casaos" "${ROOTFS_DIR}/var/log/casaos" "${ROOTFS_DIR}/DATA"
  for ini_sample in "${ROOTFS_DIR}"/etc/casaos/*.conf.sample; do
    [[ -f "${ini_sample}" ]] || continue
    target_ini="${ini_sample%.sample}"
    [[ -f "${target_ini}" ]] || cp -f "${ini_sample}" "${target_ini}"
  done
  cat > "${ROOTFS_DIR}/etc/casaos/gateway.ini" <<'EOF'
[gateway]
port = 8080
EOF

  # Install Node 22 LTS (x64 cached for fast host frontend build; arm64 installed into target /usr/local/node22)
  NODE_X64_DIR="${CACHE_DIR}/node-${NODE_VER}-linux-x64"
  if [[ ! -x "${NODE_X64_DIR}/bin/node" ]]; then
    log "Downloading Node ${NODE_VER} (x64) for Dockge frontend build..."
    curl -fsSL --retry 3 "https://nodejs.org/dist/${NODE_VER}/node-${NODE_VER}-linux-x64.tar.xz" -o "${CACHE_DIR}/node-x64.tar.xz"
    tar -xJf "${CACHE_DIR}/node-x64.tar.xz" -C "${CACHE_DIR}"
  fi
  NODE_ARM64_TGZ="${CACHE_DIR}/node-${NODE_VER}-linux-arm64.tar.xz"
  if [[ ! -s "${NODE_ARM64_TGZ}" ]]; then
    log "Downloading Node ${NODE_VER} (arm64) for target runtime..."
    curl -fsSL --retry 3 "https://nodejs.org/dist/${NODE_VER}/node-${NODE_VER}-linux-arm64.tar.xz" -o "${NODE_ARM64_TGZ}"
  fi
  mkdir -p "${ROOTFS_DIR}/usr/local/node22"
  tar -xJf "${NODE_ARM64_TGZ}" --strip-components=1 -C "${ROOTFS_DIR}/usr/local/node22"
  ln -sf /usr/local/node22/bin/node "${ROOTFS_DIR}/usr/local/bin/node"
  ln -sf /usr/local/node22/bin/npm "${ROOTFS_DIR}/usr/local/bin/npm"

  # Install Dockge natively under /opt/dockge (fast Node 22 host frontend build + arm64 prod node_modules)
  log "Installing Dockge ${DOCKGE_VERSION} into /opt/dockge..."
  DOCKGE_SRC="${CACHE_DIR}/dockge-${DOCKGE_VERSION}"
  if [[ ! -d "${DOCKGE_SRC}/.git" ]]; then
    rm -rf "${DOCKGE_SRC}"
    git clone --depth 1 --branch "${DOCKGE_VERSION}" https://github.com/louislam/dockge.git "${DOCKGE_SRC}"
  fi
  if [[ ! -d "${DOCKGE_SRC}/frontend-dist" ]]; then
    (
      export PATH="${NODE_X64_DIR}/bin:${PATH}"
      cd "${DOCKGE_SRC}"
      npm ci --ignore-scripts --no-audit --no-fund
      npm run build:frontend
    )
  fi
  mkdir -p "${ROOTFS_DIR}/opt/dockge" "${ROOTFS_DIR}/opt/dockge/data" "${ROOTFS_DIR}/opt/stacks"
  rsync -a --exclude='.git' --exclude='node_modules' "${DOCKGE_SRC}/" "${ROOTFS_DIR}/opt/dockge/"
  if [[ -r /etc/ssl/certs/ca-certificates.crt ]]; then
    cp -f /etc/ssl/certs/ca-certificates.crt "${ROOTFS_DIR}/tmp/builder-ca.crt"
  fi
  chroot "${ROOTFS_DIR}" /usr/bin/env PATH="/usr/local/node22/bin:/usr/sbin:/usr/bin:/sbin:/bin" \
    NODE_ENV=production NODE_EXTRA_CA_CERTS=/tmp/builder-ca.crt bash -euo pipefail -c '
    cd /opt/dockge
    npm ci --omit=dev --no-audit --no-fund
    rm -f /tmp/builder-ca.crt
  '

  # Install compiled sdm660-7.3.y kernel modules and kernel config metadata
  log "Installing kernel modules (${KVER})..."
  mkdir -p "${ROOTFS_DIR}/usr/lib/modules" "${ROOTFS_DIR}/boot"
  cp -a "${KERNEL_OUT}/modules/lib/modules/${KVER}" "${ROOTFS_DIR}/usr/lib/modules/"
  cp -f "${KERNEL_OUT}/Image" "${ROOTFS_DIR}/boot/vmlinuz-${KVER}"
  cp -f "${KERNEL_OUT}/config-${KVER}" "${ROOTFS_DIR}/boot/config-${KVER}"
  chroot "${ROOTFS_DIR}" depmod -a "${KVER}"

  # Apply repository rootfs overlay with strict root:root ownership
  log "Applying repository overlay/..."
  rsync -a --chown=0:0 "${ROOT_DIR}/overlay/" "${ROOTFS_DIR}/"

  chmod 0755 \
    "${ROOTFS_DIR}"/usr/bin/lavender-* \
    "${ROOTFS_DIR}"/usr/lib/lavender/*.sh \
    "${ROOTFS_DIR}"/usr/lib/lavender/*.py \
    "${ROOTFS_DIR}"/usr/local/lib/lavender/ath10k-fwencoder

  # Patch Debian firmware-atheros WCN3990 firmware-5.bin with PR #188 feature bits
  log "Patching WCN3990 firmware-5.bin with PR #188 ath10k-fwencoder feature bits..."
  chroot "${ROOTFS_DIR}" /usr/lib/lavender/patch-ath10k-firmware.sh

  # Configure hostname, timezone, locale, fstab, user accounts, initramfs & systemd services
  log "Configuring system identity (${DEFAULT_HOSTNAME}, ${DEFAULT_TIMEZONE}), user (${DEFAULT_USER}), and systemd units..."
  printf '%s\n' "${DEFAULT_HOSTNAME}" > "${ROOTFS_DIR}/etc/hostname"
  cat > "${ROOTFS_DIR}/etc/hosts" <<EOF
127.0.0.1   localhost
127.0.1.1   ${DEFAULT_HOSTNAME}.local ${DEFAULT_HOSTNAME}
::1         localhost ip6-localhost ip6-loopback
EOF

  mkdir -p "${ROOTFS_DIR}/etc/lavender"
  printf 'EDITION=%s\nROOTFS_LABEL=%s\n' "${EDITION}" "${ROOTFS_LABEL}" > "${ROOTFS_DIR}/etc/lavender/edition"

  if [[ "${EDITION}" == "dualboot-sd" ]]; then
    cat > "${ROOTFS_DIR}/etc/fstab" <<EOF
# Xiaomi Redmi Note 7 (xiaomi-lavender) Dual-Boot MicroSD Home Server fstab
# Root filesystem lives on MicroSD partition 1 (LABEL=LAVENDER_SD); Android internal eMMC is untouched.
LABEL=${ROOTFS_LABEL}  /        ext4  noatime,commit=60,errors=remount-ro  0  1
EOF
  else
    cat > "${ROOTFS_DIR}/etc/fstab" <<EOF
# Xiaomi Redmi Note 7 (xiaomi-lavender) Dedicated 24/7 Internal eMMC Home Server fstab
LABEL=${ROOTFS_LABEL}  /        ext4  noatime,commit=60,errors=remount-ro  0  1
/dev/mmcblk1p1         /mnt/sd  auto  defaults,noatime,nofail,x-systemd.device-timeout=5s  0  2
EOF
  fi

  mkdir -p "${ROOTFS_DIR}/mnt/sd" "${ROOTFS_DIR}/srv/data" "${ROOTFS_DIR}/srv/docker" "${ROOTFS_DIR}/srv/backups" "${ROOTFS_DIR}/var/lib/lavender"

  chroot "${ROOTFS_DIR}" /usr/bin/env DEBIAN_FRONTEND=noninteractive bash -euo pipefail -c '
    ln -sf "/usr/share/zoneinfo/'"${DEFAULT_TIMEZONE}"'" /etc/localtime
    printf "%s\n" "'"${DEFAULT_TIMEZONE}"'" > /etc/timezone

    sed -i "s/^# *en_US.UTF-8 UTF-8/en_US.UTF-8 UTF-8/" /etc/locale.gen
    locale-gen
    update-locale LANG=en_US.UTF-8

    if ! id -u "'"${DEFAULT_USER}"'" >/dev/null 2>&1; then
      useradd -m -s /bin/bash -G sudo,docker,adm,systemd-journal "'"${DEFAULT_USER}"'"
    fi
    echo "'"${DEFAULT_USER}"':'"${DEFAULT_PASSWORD}"'" | chpasswd
    echo "root:'"${DEFAULT_PASSWORD}"'" | chpasswd
    chown -R "'"${DEFAULT_USER}"':'"${DEFAULT_USER}"'" /srv/data /srv/docker /srv/backups

    # Allow password login over SSH (user prompted to change & add pubkey in lavender-setup)
    sed -i "s/^#*PermitRootLogin.*/PermitRootLogin yes/" /etc/ssh/sshd_config
    sed -i "s/^#*PasswordAuthentication.*/PasswordAuthentication yes/" /etc/ssh/sshd_config

    (echo "'"${DEFAULT_PASSWORD}"'"; echo "'"${DEFAULT_PASSWORD}"'") | smbpasswd -s -a "'"${DEFAULT_USER}"'" || true

    cat > /etc/initramfs-tools/modules <<MODS
ext4
mmc_block
sdhci
sdhci_pltfm
sdhci_msm
MODS
    sed -i "s/^MODULES=.*/MODULES=most/" /etc/initramfs-tools/initramfs.conf
    sed -i "s/^COMPRESS=.*/COMPRESS=gzip/" /etc/initramfs-tools/initramfs.conf
    update-initramfs -c -k "'"${KVER}"'"

    # Keep UFW disabled until lavender-firewall-init.service safely applies rules on live kernel
    sed -i "s/^ENABLED=yes/ENABLED=no/" /etc/ufw/ufw.conf

    systemctl mask systemd-networkd-wait-online.service NetworkManager-wait-online.service
    systemctl disable systemd-networkd.service systemd-networkd.socket qbootctl.service q6voiced.service droid-juicer.service 2>/dev/null || true

    for unit in \
      NetworkManager.service \
      ssh.service \
      avahi-daemon.service \
      docker.service \
      containerd.service \
      caddy.service \
      smbd.service \
      ufw.service \
      fail2ban.service \
      tailscaled.service \
      dockge.service \
      casaos-gateway.service \
      casaos-message-bus.service \
      casaos-user-service.service \
      casaos-local-storage.service \
      casaos-app-management.service \
      casaos.service \
      lavender-resize-rootfs.service \
      lavender-firstboot-firmware.service \
      lavender-autotune.service \
      lavender-firewall-init.service \
      lavender-usb-gadget.service \
      lavender-ups-guard.service \
      lavender-status-tui.service \
      lavender-net-watchdog.timer \
      lavender-backup.timer; do
      if [[ -f "/etc/systemd/system/${unit}" || -f "/lib/systemd/system/${unit}" || -f "/usr/lib/systemd/system/${unit}" ]]; then
        systemctl enable "${unit}" || true
      fi
    done

    update-ca-certificates --fresh
    apt-get clean
    rm -rf /var/lib/apt/lists/* /tmp/* /var/tmp/*
  '

  INITRD_SRC="${ROOTFS_DIR}/boot/initrd.img-${KVER}"
  [[ -f "${INITRD_SRC}" ]] || die "Expected initramfs not generated: ${INITRD_SRC}"
  cp -f "${INITRD_SRC}" "${KERNEL_OUT}/initramfs-lavender.img"
  log "Exported initramfs -> ${KERNEL_OUT}/initramfs-lavender.img ($(stat -c %s "${INITRD_SRC}") bytes)"

  rm -f "${ROOTFS_DIR}/usr/sbin/policy-rc.d" \
    "${ROOTFS_DIR}/usr/bin/qemu-aarch64-static" \
    "${ROOTFS_DIR}/etc/dpkg/dpkg.cfg.d/00-lavender-build-speed" \
    "${ROOTFS_DIR}/.lavender-stage-base" \
    "${ROOTFS_DIR}/.lavender-stage-pkgs"

  cleanup_mounts

  log "Packing ${ROOTFS_SIZE_MB} MiB ext4 rootfs image (LABEL=${ROOTFS_LABEL}) -> ${OUT_IMG}..."
  rm -f "${OUT_IMG}"
  truncate -s "${ROOTFS_SIZE_MB}M" "${OUT_IMG}"
  mke2fs -t ext4 -b 4096 -L "${ROOTFS_LABEL}" -d "${ROOTFS_DIR}" -m 1 -O ^metadata_csum_seed "${OUT_IMG}"
  e2fsck -fy "${OUT_IMG}" || true
  e2fsck -fn "${OUT_IMG}"

  log "Rootfs image built and verified: ${OUT_IMG} ($(du -h "${OUT_IMG}" | cut -f1) on disk / ${ROOTFS_SIZE_MB}M apparent)"
}

case "${STAGE}" in
  base)     stage_base ;;
  pkgs)     stage_pkgs ;;
  finalize) stage_finalize ;;
  all)
    [[ -f "${ROOTFS_DIR}/.lavender-stage-base" ]] || stage_base
    [[ -f "${ROOTFS_DIR}/.lavender-stage-pkgs" ]] || stage_pkgs
    stage_finalize
    ;;
  *) die "Invalid --stage '${STAGE}' (expected base|pkgs|finalize|all)" ;;
esac
