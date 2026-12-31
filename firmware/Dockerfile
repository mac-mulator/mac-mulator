FROM ubuntu:24.04

# Both cross compilers have the same names on an Intel and on an Apple silicon host
RUN apt-get update && apt-get install -y --no-install-recommends \
        acpica-tools build-essential ca-certificates curl gcc-aarch64-linux-gnu gcc-x86-64-linux-gnu git nasm \
        python3 python3-venv uuid-dev \
    && rm -rf /var/lib/apt/lists/*

ARG VIRT_FIRMWARE_VERSION
RUN python3 -m venv /venv && /venv/bin/pip install --no-cache-dir "virt-firmware==${VIRT_FIRMWARE_VERSION}"

# The builds have the path of the sources inside: here it is the same on every computer
ARG EDK2_TAG
ARG EDK2_COMMIT
RUN git clone --quiet --depth 1 --branch "${EDK2_TAG}" https://github.com/tianocore/edk2.git /edk2 \
    && cd /edk2 \
    && test "$(git rev-parse HEAD)" = "${EDK2_COMMIT}" \
    && git config --file .gitmodules --get-regexp path | cut -d ' ' -f 2 | grep -v '^UnitTestFrameworkPkg/' \
        | xargs git submodule update --quiet --init --depth 1 --jobs 4 \
    && make -C BaseTools -j "$(nproc)" > /dev/null

ARG DBX_TAG
ARG DBX_X64_SHA256
ARG DBX_ARM_SHA256
RUN mkdir /dbx && cd /dbx \
    && url="https://raw.githubusercontent.com/microsoft/secureboot_objects/${DBX_TAG}/PostSignedObjects/DBX" \
    && curl -fsSL -o x64.bin "${url}/amd64/DBXUpdate.bin" \
    && curl -fsSL -o arm.bin "${url}/arm64/DBXUpdate.bin" \
    && echo "${DBX_X64_SHA256}  x64.bin" | sha256sum --check \
    && echo "${DBX_ARM_SHA256}  arm.bin" | sha256sum --check
