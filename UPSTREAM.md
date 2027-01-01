# Offering the changes upstream

Read this before sending anything. Sources: libcamera's
`Documentation/contributing.rst` and `Documentation/coding-style.rst`
(as of 2026-12-30); status of the submissions as of 2027-01-01, and the linux-surface project conventions.

## libcamera

libcamera takes patches the way the Linux kernel does:

* **By e-mail to the mailing list** `libcamera-devel@lists.libcamera.org`
  (`https://lists.libcamera.org/listinfo/libcamera-devel`), sent with
  `git send-email`. There is no pull request workflow.
* **Every patch needs a `Signed-off-by:` trailer** from its author, which
  certifies the Developer's Certificate of Origin 1.1. Nobody else can add
  it for you: it has to carry your name and e-mail.
* **Patches are made against the `master` branch**, not against a release.
* Code follows `Documentation/coding-style.rst`; `utils/checkstyle.py
  <commit>` reports violations (it needs `clang-format` installed for the
  formatting part).
* Commit messages say *why*. Bugs are tracked at `https://bugs.libcamera.org/`.

### Status

The series of three patches in `upstream/` was sent to the list on
2027-01-01 (Message-ID `20270101064422.798578-1-hi@beeugene.ru`).
Two of its patches turned out to be redundant and were withdrawn in a reply:

| patch | state on master (9b18b44, 2027-01-01) |
|---|---|
| 0001 output heights up to the sensor frame | **still open, sent.** 1280x720 is still adjusted to 1280x704 |
| 0002 calculateBDSHeight for small 4:3 outputs | withdrawn: fixed by `b7a4bfe13e84` (2026-10-24). Verified on the camera: without this patch, cam captures 90 frames at 640x480, 320x240, 160x120, 1280x720, 960x540 and 1024x600 without aborting, with `_GLIBCXX_ASSERTIONS` on |
| 0003 OV9734 sensor helper | withdrawn: duplicates Guylian de Jong's helper, [patchwork 28869](https://patchwork.libcamera.org/cover/28869/) (v2 of 2026-11-12, awaiting review), which also carries the measured black level |
| 0002 green AWB gain for green (v0.4.0 only) | not needed: the IPU3 Agc was rewritten after 0.4.0 |
| 0003 centre-weighted metering + tuning (v0.4.0 only) | not needed, see "Not ready" |

The remaining patch relates to the third patch of that earlier series
("Bound viewfinder size to the ImgU limits"): that one makes the camera
advertise 1280x704, this one makes 1280x720 itself work. Which one the
reviewers prefer is open.

That earlier series was run on the camera here on master 9b18b44 (the
helper class moved to today's macro order): cam captures 90 frames at 640x480,
320x240, 1024x600, 1280x704 and 1280x720 without aborts, and a 1280x720
request is served as 1280x704.

The v2 series and later work on this sensor are on
[patchwork](https://patchwork.libcamera.org/project/libcamera/list/?q=OV9734);
the same author also has a series with lens shading fixes and an OV9734
tuning file (`.../cover/29021/`), which is the upstream answer to the
vignetting this README describes.

### Sending a follow-up

A reply goes into the same thread, so it needs the `In-Reply-To` header of
the message it answers:

```sh
git send-email --to=libcamera-devel@lists.libcamera.org reply.txt
```

`reply.txt` starts with the headers (`From:`, `To:`, `Subject:`,
`In-Reply-To:`, `References:`), an empty line, then the text.

## linux-surface

linux-surface lives on GitHub (`linux-surface/linux-surface`) and takes
issues and pull requests. **The kernel side is already proposed there, do not
open a duplicate:**

* [linux-surface/kernel#186](https://github.com/linux-surface/kernel/pull/186)
  (2026-11-03): `ipu-bridge` entry and power handling in `ov9734`, with
  runtime PM.
* [linux-surface/linux-surface#2401](https://github.com/linux-surface/linux-surface/issues/2401)
  (2026-11-18): the same as three patches with test results, s2idle included.
* [linux-surface/linux-surface#2404](https://github.com/linux-surface/linux-surface/pull/2404):
  `CONFIG_VIDEO_OV9734=m`.

The two diffs in `kernel/` here are an independent, smaller variant for
mainline 6.17.13. The proposed patches are the better ones: they power the
sensor down when it is not used, and the driver change belongs in mainline
Linux (linux-media list with `Signed-off-by`), where the sensor does not
work on this laptop either. A test report in #2401 or #186 from this machine
(RED OS 8.0.3, kernel-surface 6.17.13) is welcome; new patches are not.

Mainline Linux (checked on 2027-01-01, v7.4 and master): the `ipu-bridge`
entry is in master since 2026-11-12 (`c410e8f9c784`, by Afonso Figuinha, for
the Surface Laptop 1) and will be in v7.5; it is not in v7.4. The `ov9734`
driver still has neither the reset and clock handling nor the probe
deferral. Two series that add them are waiting on the linux-media list:
Afonso Figuinha's [4-part series](https://patchwork.linuxtv.org/project/linux-media/list/?q=ov9734&submitter=28972)
and Tin Posavec's v2 of 2026-11-09. Until one of them is merged, a mainline
kernel needs both changes.

## Not ready for upstream

* The centre-weighted metering (`centreWeight`) is a simple webcam-oriented
  heuristic on top of the 0.4.0 Agc. Master has a different Agc with
  metering modes; whether it covers this use case was not checked.
* `ov9734.yaml` is not a calibration. Upstream tuning files carry measured
  sensor data; this one only sets two algorithm parameters.
