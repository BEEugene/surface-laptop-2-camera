# Front camera of the Microsoft Surface Laptop 1/2 on Linux

Makes the built-in front camera (OmniVision OV9734 on Intel IPU3) work on
Microsoft Surface Laptop 1 and 2 with a [linux-surface] kernel.

Tested on a Surface Laptop 2 with RED OS 8.0.3, `kernel-surface` 6.17.13
and 6.19.8 (Fedora 41 and 42 builds from the linux-surface repository),
libcamera 0.4.0,
PipeWire 1.2.7, Chromium 152. The parts that are specific to that
distribution are marked below.

Of the libcamera fixes, the output height limit and the sensor helper were
also run on the camera on libcamera master 0.8.0 with `cam`. The 640x480
abort is already fixed on master. The kernel side is already proposed to
linux-surface ([kernel#186], [#2401]); see [UPSTREAM.md](UPSTREAM.md).

## What works

* The camera is enumerated by libcamera and exposed to applications through
  PipeWire (`cam`, GStreamer, Chromium and Chromium-based browsers).
* 1280x720 at ~28 fps, 640x480 at 30 fps.
* Automatic exposure and white balance, with the face in the centre of the
  frame weighted more than a bright background.

## What does not work

* **Autofocus**: the camera module has no focus actuator, the lens is fixed.
* **Widths that are not a multiple of 64** (800x600, 854x480, 720x576, ...):
  the ImgU pads the line stride of such frames to 64 pixels, which libcamera
  cannot express, so the size is adjusted to the next lower one. Chromium
  checks every frame against the size it negotiated and its video capture
  service aborts on a mismatch ("Lost connection to the camera" on test
  sites). Use sizes such as 640x480, 1280x720, 960x540, 1024x600.
* **Lens shading**: the uncalibrated pipeline shows about 2x vignetting in
  the corners. libcamera's IPU3 IPA has no lens shading correction and there
  is no calibration data for this module.
* In a dark room the image gets noisy: at 30 fps the exposure is limited to
  33 ms, only the gain is raised.

## How it works

Four pieces, in the order light travels:

1. **`ipu-bridge`** (`kernel/src/ipu-bridge.c`, with the diff in `kernel/`).
   The bridge tells the IPU3 which clock frequency to program for the sensor
   and attaches the sensor to the CSI-2 receiver. The OV9734 of the Surface
   Laptop 1/2 is missing from its table; one line adds it.

2. **`ov9734`** (`kernel/src/ov9734.c`, diff in `kernel/`).
   On this laptop the ACPI power-on method of the sensor does nothing. The
   19.2 MHz clock is a GPIO-gated oscillator and the reset line is a plain
   GPIO, both provided by the `int3472` driver. The mainline driver requests
   neither, so the sensor never answers on I2C. The patched driver enables the
   clock and releases the reset before identifying the sensor, and defers its
   probe until the bridge has attached its firmware node instead of failing
   for good. The deferral is needed in two places: without the graph
   endpoint (seen on 6.19) and without the `clock-frequency` property (seen on
   6.17, where the driver is built into the kernel and probes first).

3. **libcamera** (`libcamera/*.patch`, five commits against v0.4.0).
   * `ipa: libipa: Add the OV9734 sensor helper and properties`: without it
     the IPU3 IPA cannot run for this sensor.
   * `ipa: ipu3: agc: Use the green AWB gain for the green channel`: a bug
     that made the exposure metering see the scene about twice as bright as
     it is. The picture was dark in room light.
   * `ipa: ipu3: agc: Meter towards the centre of the frame, add ov9734
     tuning`: centre-weighted metering and an `ov9734.yaml` tuning file that
     raises the luminance target from 0.16 to 0.24 (the face gets about a
     quarter brighter, with moderate noise and clipping).
   * `libcamera: pipeline: ipu3: Allow output heights up to the sensor frame`:
     a request for 1280x720 was adjusted to 1280x704, which crashes
     Chromium (see above).
   * `libcamera: pipeline: ipu3: Fix calculateBDSHeight for small 4:3
     outputs`: libcamera aborted on 640x480 with assertions enabled in the
     C++ library, taking PipeWire and the sound down with it.

4. **Browsers**: Chromium takes cameras through PipeWire only with the
   feature flag `WebRtcPipeWireCamera` (`chrome://flags`, "PipeWire Camera
   support"), otherwise it looks for V4L2 devices, which the IPU3 is not.
   Access is granted through the xdg desktop portal; on KDE Plasma 5 the
   permission dialog of the portal is shown once per application.

## Building and installing

Requirements: a running linux-surface kernel with its `-devel` package,
`meson`, `ninja`, `git`, and the development packages libcamera needs
(`glib2-devel`, `gnutls-devel`, `libyaml-devel`, `yaml-cpp-devel`,
`libdrm-devel`, `systemd-devel`, `libjpeg-turbo-devel`, `libtiff-devel`,
`python3-jinja2`, `libevent-devel` on RPM-based systems).

```sh
scripts/build-kernel-modules.sh   # ipu-bridge.ko, ov9734.ko for the running kernel
scripts/build-libcamera.sh        # libcamera 0.4.0 with the patches
sudo scripts/install.sh           # modules, libcamera to /usr/local, restarts PipeWire
sudo reboot                        # the sensor is probed at boot
```

Check:

```sh
cam --list
cam -c 1 --stream width=1280,height=720 --capture=10
```

Uninstall: delete `/lib/modules/$(uname -r)/updates/{ipu-bridge,ov9734}.ko`,
run `sudo depmod -a`, remove the files listed by
`find /usr/local -name '*libcamera*'` and `/usr/local/bin/cam`, remove
`/etc/ld.so.conf.d/local-lib64.conf` if you do not need it, run `sudo ldconfig`.

### After a kernel update

The two modules are built for one exact kernel version. Run
`scripts/build-kernel-modules.sh` and `sudo scripts/install.sh` again, then
reboot; libcamera does not depend on the kernel.

### Distributions with an older toolchain (RED OS 8, RHEL 9 clones)

The Fedora build of `kernel-surface` is compiled with GCC 14 and its host
tools (`objtool`, `modpost`) need glibc 2.38. `build-kernel-modules.sh`
detects both cases: it builds `objtool` locally, rebuilds `modpost`, fetches
the one script missing from the `-devel` tree from the kernel sources of the
same version, and compiles through `scripts/gcc-wrap`, which replaces the
GCC 14 flag `-fmin-function-alignment=16` by `-falign-functions=16`.

## Tuning

`ov9734.yaml` (inside the third libcamera patch, installed to
`/usr/local/share/libcamera/ipa/ipu3/`) has two knobs:

| key | default | meaning |
|---|---|---|
| `relativeLuminanceTarget` | 0.16 | brightness the auto exposure aims at; 0.24 here |
| `centreWeight` | 4 | how much more the centre of the frame counts than the corners; 0 is a plain average |

Edit the installed file and restart the application; no rebuild is needed.

## Repository layout

```
kernel/    the two patched driver sources, a Makefile, and their diffs
           (0001 is against mainline Linux 6.17.13, 0002 against the
           ipu-bridge.c of the linux-surface camera patch set)
libcamera/ five patches, to be applied in order on libcamera v0.4.0
scripts/   build and install scripts
```

## Credits and licences

* [linux-surface] for the kernel and its camera patch set. `ipu-bridge.c`
  here is mainline 6.17.13 with that patch set applied (Hans de Goede's
  INT3472 / ipu-bridge series) plus the one-line OV9734 entry.
* Kernel sources: GPL-2.0, as in Linux. libcamera: LGPL-2.1-or-later, as
  upstream; the tuning file is CC0-1.0 like the other libcamera tuning files.
* The libcamera patches are made against v0.4.0, the version the tested
  distribution ships. [UPSTREAM.md](UPSTREAM.md) says which of them are still
  relevant for the current libcamera and how to offer them there (libcamera
  takes patches by mailing list with a `Signed-off-by` trailer).

[linux-surface]: https://github.com/linux-surface/linux-surface
[kernel#186]: https://github.com/linux-surface/kernel/pull/186
[#2401]: https://github.com/linux-surface/linux-surface/issues/2401
