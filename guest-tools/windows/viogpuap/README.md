# viogpuap

The helper that VioGpu Resolution Service (`vgpusrv`) runs in each user session, to give Windows the resolution set by
the host when the VM window is resized. From `viogpu/viogpuap` and `viogpu/shared` of
[kvm-guest-drivers-windows](https://github.com/virtio-win/kvm-guest-drivers-windows), at d7a18a74eeb2, with these changes:

- `GpuAdaptersMgr::FindDisplayDevice` goes on after an adapter that is not a virtio one. Upstream stops there, and when
  Windows lists Microsoft Basic Display first the virtio GPU is never found, so the resolution never changes
- `GpuAdapter::UpdateDisplayConfig` reads only the active display paths. With all of them, upstream can change an
  inactive one, with no effect
- the results of `QueryDisplayConfig` and `SetDisplayConfig` are in the log, `viogpuap.log` in the user's folder
- `compat.h`, `d3dkmthk.h` and the signature of `wmain` let it build with zig, without the Windows Driver Kit

`build.sh` puts it in the place of the one of virtio-win.
