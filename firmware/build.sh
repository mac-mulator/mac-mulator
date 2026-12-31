#!/bin/bash
#
# Builds the UEFI firmwares of MacMulator from EDK2, and replaces the ones in MacMulator/Resources. It needs Docker.
# It is not part of the build of the app: run it by hand to update the firmwares, and commit them. See README.md.
set -euo pipefail

export EDK2_TAG=edk2-stable202611
export EDK2_COMMIT=556dcfb466e9f05affeaff881d738807f8156d3c
export VIRT_FIRMWARE_VERSION=26.12.1
# https://github.com/microsoft/secureboot_objects: the boot loaders that Secure Boot must refuse
export DBX_TAG=v1.7.2
export DBX_X64_SHA256=2089e3125e611376cb44326b5765674255443b2484f88de97251939d18055f68
export DBX_ARM_SHA256=ec68522271e9ac6c936c8731ce0d74417f8ed39296e85ab0e5801af195459214

if [ "${1:-}" != --in-container ]; then
    cd "$(dirname "$0")"
    IMAGE=macmulator-firmware
    BUILD_ARGS=()
    for NAME in EDK2_TAG EDK2_COMMIT VIRT_FIRMWARE_VERSION DBX_TAG DBX_X64_SHA256 DBX_ARM_SHA256; do
        BUILD_ARGS+=(--build-arg "${NAME}")
    done
    docker build "${BUILD_ARGS[@]}" -t "${IMAGE}" .
    docker run --rm -v "$PWD:/firmware:ro" -v "$PWD/../MacMulator/Resources:/output" "${IMAGE}" /firmware/build.sh --in-container
    {
        echo "edk2 ${EDK2_TAG} (${EDK2_COMMIT})"
        echo "virt-firmware ${VIRT_FIRMWARE_VERSION}"
        echo "secureboot_objects ${DBX_TAG}"
        echo
        (cd ../MacMulator/Resources && shasum -a 256 EFI_ARM.fd EFI_VARS_ARM.fd EFI_x64.fd SECURE_EFI_ARM.fd SECURE_EFI_VARS_ARM.fd SECURE_EFI_x64.fd)
    } > VERSION
    cat VERSION
    exit 0
fi

export WORKSPACE=/edk2 PYTHON_COMMAND=python3 GCC_X64_PREFIX=x86_64-linux-gnu- GCC_AARCH64_PREFIX=aarch64-linux-gnu-
cd "${WORKSPACE}"
git apply /firmware/patches/*.patch
cp /firmware/logo/Logo.bmp /firmware/logo/LogoSecure.bmp MdeModulePkg/Logo/
# The script of EDK2 reads the arguments of this one, and uses variables that are not set
set --
set +u
# shellcheck disable=SC1091
. ./edksetup.sh > /dev/null
set -u

WORK=$(mktemp -d)

# build_firmware <platform> <architecture> <secure boot> <options>: leaves the files in ${WORK}/<architecture>-<secure boot>
build_firmware() {
    local PLATFORM=$1 ARCH=$2 SECURE_BOOT=$3 LOG="${WORK}/$2-$3.log"
    shift 3
    echo "Building ${PLATFORM}, Secure Boot ${SECURE_BOOT}"
    rm -rf Build
    if ! build -n "$(nproc)" -t GCC -b RELEASE -a "${ARCH}" -p "${PLATFORM}" -D SECURE_BOOT_ENABLE="${SECURE_BOOT}" -D TPM2_ENABLE=TRUE \
        -D FIRMWARE_VER="MacMulator ${EDK2_TAG}" "$@" > "${LOG}" 2>&1; then
        tail -n 50 "${LOG}"
        exit 1
    fi
    mkdir "${WORK}/${ARCH}-${SECURE_BOOT}"
    cp Build/*/RELEASE_GCC/FV/*.fd "${WORK}/${ARCH}-${SECURE_BOOT}/"
}

# enroll_keys <firmware or variables> <dbx> <output>: without the keys, Secure Boot stays off
enroll_keys() {
    local CERTS MICROSOFT=77fa9abd-0359-4d32-bd60-28f4e78f784b
    CERTS=$(echo /venv/lib/python3*/site-packages/virt/firmware/certs/microsoft.com)
    # The certificates of 2011 expire in 2026, but the installation media signed with them are still around
    /venv/bin/virt-fw-vars --input "$1" --output "$3" \
        --set-pk 8be4df61-93ca-11d2-aa0d-00e098032b8c /firmware/keys/MacMulator-PK.pem \
        --add-kek "${MICROSOFT}" "${CERTS}/ms-kek-2011.pem" \
        --add-kek "${MICROSOFT}" "${CERTS}/ms-kek-2023.pem" \
        --add-db "${MICROSOFT}" "${CERTS}/windows-2011.pem" \
        --add-db "${MICROSOFT}" "${CERTS}/windows-2023.pem" \
        --add-db "${MICROSOFT}" "${CERTS}/ms-uefi-2011.pem" \
        --add-db "${MICROSOFT}" "${CERTS}/ms-uefi-2023.pem" \
        --set-dbx "$2" \
        --sb
}

# pad <file> <output>: Qemu wants the flash of the ARM machine to be of 64 MB
pad() {
    cp "$1" "$2"
    truncate -s 64M "$2"
}

# SMM_REQUIRE stays off: the hypervisor of macOS has no System Management Mode
X64_OPTIONS=(-D FD_SIZE_4MB -D SMM_REQUIRE=FALSE)
# Older Linux distributions do not start otherwise: their boot loaders run code from data memory, and misuse the
# protocol of the memory attributes
ARM_OPTIONS=(
    --pcd gEfiMdeModulePkgTokenSpaceGuid.PcdDxeNxMemoryProtectionPolicy=0xC000000000007FD1
    --pcd gUefiOvmfPkgTokenSpaceGuid.PcdUninstallMemAttrProtocol=TRUE
)

for SECURE_BOOT in FALSE TRUE; do
    build_firmware OvmfPkg/OvmfPkgX64.dsc X64 "${SECURE_BOOT}" "${X64_OPTIONS[@]}"
    build_firmware ArmVirtPkg/ArmVirtQemu.dsc AARCH64 "${SECURE_BOOT}" "${ARM_OPTIONS[@]}"
done

cd "${WORK}"
enroll_keys X64-TRUE/OVMF.fd /dbx/x64.bin SECURE_EFI_x64.fd
enroll_keys AARCH64-TRUE/QEMU_VARS.fd /dbx/arm.bin secure-vars-arm.fd
cp X64-FALSE/OVMF.fd EFI_x64.fd
pad AARCH64-FALSE/QEMU_EFI.fd EFI_ARM.fd
pad AARCH64-FALSE/QEMU_VARS.fd EFI_VARS_ARM.fd
pad AARCH64-TRUE/QEMU_EFI.fd SECURE_EFI_ARM.fd
pad secure-vars-arm.fd SECURE_EFI_VARS_ARM.fd
# In place, so that the files keep their owner
for FILE in EFI_ARM EFI_VARS_ARM EFI_x64 SECURE_EFI_ARM SECURE_EFI_VARS_ARM SECURE_EFI_x64; do
    cat "${FILE}.fd" > "/output/${FILE}.fd"
done
