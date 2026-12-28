IMAGE_NAME ?= lavender-debian-builder:latest
EDITION ?= emmc
KERNEL_BRANCH ?= sdm660-7.3.y
KERNEL_COMMIT ?= 7a8151b7c7
DEBIAN_SUITE ?= trixie
ROOTFS_SIZE_MB ?= 5120
DEFAULT_HOSTNAME ?= lavender
DEFAULT_TIMEZONE ?= Asia/Damascus

CA_MOUNT := $(if $(wildcard /etc/ssl/certs/ca-certificates.crt),-v /etc/ssl/certs/ca-certificates.crt:/etc/ssl/certs/ca-certificates.crt:ro,)
DOCKER_RUN = docker run --rm --privileged \
	-v "$(CURDIR):/workspace" \
	$(CA_MOUNT) \
	-e EDITION="$(EDITION)" \
	-e KERNEL_BRANCH="$(KERNEL_BRANCH)" \
	-e KERNEL_COMMIT="$(KERNEL_COMMIT)" \
	-e DEBIAN_SUITE="$(DEBIAN_SUITE)" \
	-e ROOTFS_SIZE_MB="$(ROOTFS_SIZE_MB)" \
	-e DEFAULT_HOSTNAME="$(DEFAULT_HOSTNAME)" \
	-e DEFAULT_TIMEZONE="$(DEFAULT_TIMEZONE)" \
	$(IMAGE_NAME)

.PHONY: help docker-build kernel rootfs bootimg bootimg-minimal sdcard-img recovery-zips release-bundle all dualboot-sd all-both test audit vm-smoke clean

help:
	@echo "Xiaomi Redmi Note 7 (xiaomi-lavender) 24/7 Headless Debian Home Server OS"
	@echo "Supports EDITION=emmc (Dedicated Internal eMMC) and EDITION=dualboot-sd (Dual-Boot MicroSD)"
	@echo ""
	@echo "Targets:"
	@echo "  make docker-build                 Build the reproducible x86_64->aarch64 Docker toolchain image"
	@echo "  make kernel                       Cross-compile sdm660-7.3.y kernel + Tianma/Shenchao/BOE DTBs"
	@echo "  make rootfs [EDITION=...]         Build Debian $(DEBIAN_SUITE) arm64 server rootfs + initramfs"
	@echo "  make bootimg [EDITION=...]        Pack boot/boot-sd images + vbmeta.img"
	@echo "  make bootimg-minimal              Pack boot images + vbmeta.img with minimal test initramfs"
	@echo "  make sdcard-img                   Pack BalenaEtcher/Rufus MBR full-disk MicroSD image"
	@echo "  make recovery-zips [EDITION=...]  Build TWRP/OrangeFox flashable zips"
	@echo "  make release-bundle [EDITION=...] Compress images + build recovery zips + SHA256SUMS"
	@echo "  make all [EDITION=...]            Run complete end-to-end build pipeline for one edition"
	@echo "  make dualboot-sd                  Shortcut: make all EDITION=dualboot-sd"
	@echo "  make all-both                     Build BOTH Dedicated eMMC and Dual-Boot MicroSD releases"
	@echo "  make test                         Run static lint, kconfig, geometry, UPS & both mock-TWRP harnesses"
	@echo "  make audit [EDITION=...]          Run deep Debian rootfs audit for selected edition"
	@echo "  make vm-smoke [EDITION=...]       Boot built rootfs/SD disk live in qemu-system-aarch64"
	@echo "  make clean                        Remove build/, work/, and out/"

docker-build:
	docker build -f docker/Dockerfile.builder -t $(IMAGE_NAME) .

kernel:
	$(DOCKER_RUN) ./scripts/build-kernel.sh

rootfs:
	$(DOCKER_RUN) ./scripts/build-rootfs.sh

bootimg:
	$(DOCKER_RUN) ./scripts/build-bootimg.sh

bootimg-minimal:
	$(DOCKER_RUN) ./scripts/build-bootimg.sh --minimal-initramfs

sdcard-img:
	$(DOCKER_RUN) ./scripts/build-sdcard-img.sh

recovery-zips:
	@if [ "$(EDITION)" = "dualboot-sd" ]; then \
		$(DOCKER_RUN) ./scripts/build-dualboot-zips.sh; \
	else \
		$(DOCKER_RUN) ./scripts/build-flashable-zip.sh; \
	fi

release-bundle:
	$(DOCKER_RUN) ./scripts/build-release-bundle.sh

all:
	$(DOCKER_RUN) ./scripts/build-all.sh

dualboot-sd:
	$(MAKE) all EDITION=dualboot-sd

all-both:
	$(MAKE) all EDITION=emmc
	$(MAKE) rootfs EDITION=dualboot-sd
	$(MAKE) bootimg EDITION=dualboot-sd
	$(MAKE) release-bundle EDITION=dualboot-sd

test:
	$(DOCKER_RUN) ./tests/run-tests.sh

audit:
	$(DOCKER_RUN) ./tests/test-rootfs-audit.sh

vm-smoke:
	EDITION="$(EDITION)" ./scripts/vm-smoke-test.sh

clean:
	rm -rf build work out
