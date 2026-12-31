# UEFI firmware

MacMulator ships its own builds of [EDK2](https://github.com/tianocore/edk2), in `MacMulator/Resources`:

| Files | Architecture | Secure Boot |
|---|---|---|
| `EFI_x64.fd` | x86_64 | No |
| `SECURE_EFI_x64.fd` | x86_64 | Yes |
| `EFI_ARM.fd`, `EFI_VARS_ARM.fd` | ARM64 | No |
| `SECURE_EFI_ARM.fd`, `SECURE_EFI_VARS_ARM.fd` | ARM64 | Yes |

On x86_64 the variables are at the start of the firmware, on ARM64 they are in a file of their own.

They are not built with the app: the files are in the repository, and `VERSION` tells what they were built from.

## Building

It needs Docker, on an Intel or an Apple silicon computer:

```sh
firmware/build.sh
```

It downloads EDK2 at the version written at the start of the script, builds the firmwares, replaces the files in
`MacMulator/Resources` and updates `VERSION`. Commit all of them together.

To update EDK2, change `EDK2_TAG` and `EDK2_COMMIT`. Keep the size of the variables (528 KB on x86_64, 768 KB on ARM64):
the VMs carry them from a boot mode to the other. Before committing, start Windows 11, some old and new Linux
distributions, and macOS with OpenCore.

`patches/0003-Map-the-TPM-of-the-ARM-virt-machine.patch` fixes a bug of EDK2: without it, the ARM64 firmware crashes when
the VM has a TPM, as Windows 11 does. When updating, check whether it is still needed.

`patches/0004-Keep-the-ramfb-of-virtio-ramfb.patch` is for the `virtio-ramfb` card of UTM's Qemu. EDK2 would use it as a
`virtio-gpu` too, and turn that off when the guest starts: the screen of Windows, which has no driver for it when it is
installed, could stay at "Display output is not active".

The patch recognizes the card from the `etc/ramfb` file of Qemu, which a plain `ramfb` has too. The guest has nothing better:
`virtio-ramfb` and `virtio-gpu-pci` have the same PCI IDs. The firmware that UTM ships with Qemu 10.0.12 uses the same file.
This is safe because MacMulator gives a VM one video card, and Qemu refuses a `ramfb` next to a `virtio-ramfb`. Only a custom
command can have a `ramfb` and a separate `virtio-gpu`: the firmware then draws on the `ramfb` alone, and the `virtio-gpu`
turns on when the guest loads its driver.

When updating Qemu, check that `hw/display/ramfb.c` still uses `etc/ramfb` for `virtio-ramfb`. The newest patches of UTM's EDK2
expect `etc/virtio-ramfb` and a framebuffer in the PCI card: with such a Qemu this patch has no effect, and theirs is needed.

## Secure Boot keys

`build.sh` enrolls them in the variables of the Secure Boot firmwares:

- the platform key of MacMulator (`keys/MacMulator-PK.pem`, only the certificate);
- the certificates of Microsoft of 2011 and 2023, for Windows and for the Linux distributions;
- the list of the revoked boot loaders, from [secureboot_objects](https://github.com/microsoft/secureboot_objects).

EDK2 refuses to start with Secure Boot when the variables are in the flash and the machine has no System Management Mode,
as with the hypervisor of macOS: `patches/0002-Allow-Secure-Boot-without-SMM.patch` removes the check. The boot loaders are
still verified, but the kernel of the guest can change the keys. The ARM64 firmware has the same limit, without the check.
Qemu can protect the variables with its `uefi-vars` device, which MacMulator does not use yet.

## Logo

The firmware shows, in this order:

1. the logo that MacMulator passes to Qemu, a BMP file:
   `-fw_cfg name=opt/org.macmulator/logo,file=<bmp>`, or `opt/org.macmulator/logo-secure` when Secure Boot is active;
2. the embedded one, `logo/Logo.bmp` or `logo/LogoSecure.bmp`.

The logo with the padlock is shown only when the firmware enforces Secure Boot.

Each edition of MacMulator has the logos with its own icon: `Logo*.bmp` the App Store one, `LogoEE*.bmp` the Enthusiast one.
On every start they are copied into the VM, so it shows the edition that runs it. `logo/make_logo.py` makes them from the
icons (it needs Pillow). The app gets the new ones at its next build, the firmwares when they are built again:

```sh
firmware/logo/make_logo.py docs/images/icon.png firmware/logo Logo
firmware/logo/make_logo.py docs/images/icon-ee.png firmware/logo LogoEE
```
