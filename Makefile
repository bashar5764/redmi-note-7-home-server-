IMAGE_NAME ?= lavender-debian-builder:latest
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
	-e KERNEL_BRANCH="$(KERNEL_BRANCH)" \
	-e KERNEL_COMMIT="$(KERNEL_COMMIT)" \
	-e DEBIAN_SUITE="$(DEBIAN_SUITE)" \
	-e ROOTFS_SIZE_MB="$(ROOTFS_SIZE_MB)" \
	-e DEFAULT_HOSTNAME="$(DEFAULT_HOSTNAME)" \
	-e DEFAULT_TIMEZONE="$(DEFAULT_TIMEZONE)" \
	$(IMAGE_NAME)

.PHONY: help docker-build kernel rootfs bootimg bootimg-minimal recovery-zips release-bundle all test audit vm-smoke clean

help:
	@echo "Xiaomi Redmi Note 7 (xiaomi-lavender) 24/7 Headless Debian Home Server OS"
	@echo ""
	@echo "Targets:"
	@echo "  make docker-build     Build the reproducible x86_64->aarch64 Docker toolchain image"
	@echo "  make kernel           Cross-compile sdm660-7.3.y kernel + Tianma/Shenchao/BOE DTBs"
	@echo "  make rootfs           Build Debian $(DEBIAN_SUITE) arm64 server rootfs + initramfs"
	@echo "  make bootimg          Pack boot-{tianma,shenchao,boe}.img + vbmeta.img"
	@echo "  make bootimg-minimal  Pack boot images + vbmeta.img with minimal test initramfs"
	@echo "  make recovery-zips    Build TWRP/OrangeFox flashable zips into out/release/"
	@echo "  make release-bundle   Compress rootfs + build recovery zips + SHA256SUMS"
	@echo "  make all              Run complete end-to-end build pipeline inside Docker"
	@echo "  make test             Run static lint, kernel config, geometry, UPS unit, and mock-TWRP tests"
	@echo "  make audit            Run deep Debian rootfs audit (systemd, Docker, CasaOS, Dockge, fw, e2fsck)"
	@echo "  make vm-smoke         Boot built rootfs in qemu-system-aarch64 and assert live server health"
	@echo "  make clean            Remove build/, work/, and out/"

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

recovery-zips:
	$(DOCKER_RUN) ./scripts/build-flashable-zip.sh

release-bundle:
	$(DOCKER_RUN) ./scripts/build-release-bundle.sh

all:
	$(DOCKER_RUN) ./scripts/build-all.sh

test:
	$(DOCKER_RUN) ./tests/run-tests.sh

audit:
	$(DOCKER_RUN) ./tests/test-rootfs-audit.sh

vm-smoke:
	./scripts/vm-smoke-test.sh

clean:
	rm -rf build work out
