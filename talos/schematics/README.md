# RK1 NPU image

The [NPU schematic](turingrk1-npu.yaml) keeps the Turing RK1 board
overlay and adds the Rockchip NPU extension. It was tested with Talos v1.14.7.
Use this schematic for subsequent upgrades of NPU-enabled workers. The
default installer can omit both the board overlay and the driver.

Before an upgrade, compare the running schematic with the proposed one,
retain the original installer reference for recovery, and check workload
disruption and local storage. Submit only the public schematic to
[Image Factory](https://factory.talos.dev/). Verify the returned schematic
and the ARM64 installer for the selected Talos release. Upgrade one worker
at a time with draining enabled.

After reboot, set `NODE` to the selected worker address and verify the host.

```sh
talosctl -n "${NODE:?set NODE to one worker}" get extensions
talosctl -n "$NODE" read /proc/modules | grep '^rocket '
talosctl -n "$NODE" ls /sys/bus/platform/drivers/rocket
talosctl -n "$NODE" ls /dev/accel
```

Expect `rockchip-rknn`, a live `rocket` module, three bound NPU cores and
one `accel0` device. Verify node readiness, scheduling, pods and Flux before
any further rollout. Kubernetes device allocation and workload inference
need separate tests.
