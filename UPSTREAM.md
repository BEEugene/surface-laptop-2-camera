# Offering the changes upstream

Read this before sending anything. Sources: libcamera's
`Documentation/contributing.rst` and `Documentation/coding-style.rst`
(as of 2026-12-30), and the linux-surface project conventions.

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

### What to send

The five patches in `libcamera/` are made against v0.4.0 because that is the
version the tested distribution ships. For upstream:

| patch | applies to master as is | note |
|---|---|---|
| 0001 sensor helper and properties | no, context moved | ported version in `upstream/`, see below |
| 0002 green AWB gain for green | not needed | the IPU3 Agc was rewritten after 0.4.0; the bug is gone in master |
| 0003 centre-weighted metering + tuning | not needed | same rewrite; keep it for the 0.4.0 build only |
| 0004 output heights up to the sensor frame | yes | still present in master |
| 0005 calculateBDSHeight for small 4:3 outputs | yes | still present in master |

So three changes are worth sending: 0004, 0005, and the sensor support from
0001.

### How to prepare them

```sh
git clone https://git.libcamera.org/libcamera/libcamera.git
cd libcamera
git config user.name "Your Name"            # must match the Signed-off-by
git config user.email "you@example.com"

# 0004 and 0005 apply unchanged
git am -s /path/to/this/repo/libcamera/0004-*.patch   # then amend, see below
git am -s /path/to/this/repo/libcamera/0005-*.patch

# the sensor helper: apply `upstream/0001-*.patch` (the ported one) with -s
```

The ported sensor patch (`upstream/0001-ipa-libipa-Add-the-OV9734-sensor-helper-and-properties.patch`,
against master of 2026-12-18) was run on the camera together with the two
fixes on master (2027-01-01): cam captures 90 frames at each of seven
sizes without aborts, and 1280x720 is delivered as requested. Reviewers
may ask for an `exposureMargin_` value: the Linux driver keeps a margin
of 4 lines (`OV9734_EXPOSURE_MAX_MARGIN`).

`git am -s` adds your `Signed-off-by`. The patches carry the placeholder
author `beeugene <beeugene@users.noreply.github.com>`: if that is not your
identity, reset it with `git commit --amend --reset-author --no-edit` on each
commit. Then run `utils/checkstyle.py HEAD~3..HEAD`, and send:

```sh
git send-email --to=libcamera-devel@lists.libcamera.org HEAD~3..HEAD
```

### Sending

`git send-email` needs the patches as files; the cover letter is in
`upstream/cover-letter.txt`:

```sh
mkdir -p /tmp/ipu3 && git format-patch -o /tmp/ipu3 HEAD~3..HEAD
cp upstream/cover-letter.txt /tmp/ipu3/0000-cover-letter.patch   # replace the generated one
git send-email --to=libcamera-devel@lists.libcamera.org /tmp/ipu3/
```

`git send-email` expects a mail file; `upstream/cover-letter.txt` already has
that form (a `Subject:` line, an empty line, the text), so it can be copied
over the generated letter as is. Before sending, add your name after
"Regards,". The letter states what was tested and keeps the limitations
honest (no calibration data, no autofocus).

## linux-surface

linux-surface lives on GitHub (`linux-surface/linux-surface`) and takes
issues and pull requests. The kernel side is two diffs in `kernel/`:

* `0002`, the one-line `OVTI9734` entry for `ipu-bridge`, applies to the
  `ipu-bridge.c` of the linux-surface camera patch set for 6.17.
* `0001`, the `ov9734` driver change, applies to mainline 6.17.13. In the
  long run it belongs in mainline Linux (the sensor does not work there
  on this laptop either), which again means a mailing list with
  `Signed-off-by`: the linux-media list.

## Not ready for upstream

* The centre-weighted metering (`centreWeight`) is a simple webcam-oriented
  heuristic on top of the 0.4.0 Agc. Master has a different Agc with
  metering modes; whether it covers this use case was not checked.
* `ov9734.yaml` is not a calibration. Upstream tuning files carry measured
  sensor data; this one only sets two algorithm parameters.
