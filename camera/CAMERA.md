# G0245D rear camera (imx258) - board-side camera configuration

Everything in this directory is copied to `/vendor/etc/camera/` by
`device/gree/g0245d/device.mk`.  The generic mm-camera platform stack lives in
`device/gree/msm8996-common`; only the parts that are decided by *this board's*
sensor module (CMOS model, tuning data, EEPROM/actuator/flash parts) belong
here.

## Files

| file | purpose | source |
|------|---------|--------|
| `msm8996_camera.xml` | `CameraModuleConfig` list the daemon parses at start-up (which sensor lib to load, CCI/CSI wiring, lens data) | rewritten from the stock Gree XML, rear entry only |
| `imx258_chromatix.xml` | tuning file: lists the 24 `libchromatix_imx258_*` blocks the ISP uses for preview/video/snapshot/HFR | `work/proprietary_vendor_xiaomi_natrium` (Mi 5s, same imx258 module family) |

No file in this directory is binary-patched.  The only patched blob of the
whole camera bring-up is `mm-qcamera-daemon`, which lives in
`device/gree/msm8996-common/camera_blobs/` next to its own `BLOBS.md`.

## Why only the rear module is listed

The stock front module is `ov8856_cmb199` (+`ov8858` as an alternate).  Its
Gree sensor library is a mm-camera **2.2.0** generation build: its embedded
`sensor_lib_t` layout does not match what the 2.11 sensor module expects, so
`module_sensor_update_settings_size()` computes a negative size and the whole
sensor-module init aborts - which kills the rear camera as well.  A front
`CameraModuleConfig` must not be added back until an ov8856 library of the
2.11 generation exists.  This is why the XML carries a single entry even though
the board has two camera modules.

## Flash: `<FlashName>pmic</FlashName>` and the 2.11 `libflash_pmic.so`

The board has a PMIC flash (PMI8996 `pmi8994_flash0/1`, node
`led_flash0: qcom,camera-flash` inherited from
`msm8996-camera-sensor-mtp.dtsi`).  Keeping the *stock Gree* `libflash_pmic.so`
with `<FlashName>pmic</FlashName>` breaks the whole camera:

```
<SENSOR> flash_load_lib: Loading library libflash_pmic.so
<SENSOR> flash_init: invalid flash driver type = 3
<SENSOR> module_sensor_flash_init: sensor_failure : LED_FLASH_INIT failed
<SENSOR> module_sensor_offload_init_config: failed
<SENSOR> module_sensor_query_mod: fatal: init_config event completion failed -1 (0)
<MCT>    mct_pipeline_query_modules: Query mod failed on sensor
```

`module_sensor_query_mod()` is the function that fills `cam_capability_t`, so
that failure leaves `picture_sizes_tbl_cnt == 0` /
`active_array_size == 0x0`; the HAL then advertises no stream configuration and
every camera app dies on open with
`java.lang.AssertionError: At least one stream configuration for
IMPLEMENTATION_DEFINED must exist`.

The reason is the driver type the library exports: the Gree build reports type
3 (`FLASH_DRIVER_DEFAULT`), which the 2.11 flash module rejects.  The library in
the vendor tree is therefore taken from the **LeEco** mm-camera 2.11 blob set
(`s2`/`zl1` builds, sha1 in `proprietary-files.txt`); those report a type the
2.11 module accepts *and* that matches the `FLASH_DRIVER_PMIC` that
`msm_flash_init()` derives from this board's device tree (no `qcom,cci-master`
on the flash node, `qcom,flash-source` present).  A mismatch there is visible
only in the kernel log:

```
msm_flash_init:479 msm_flash_init:479 invalid flash_driver_type
```

With a matching library the daemon logs `flash_init: Enter` /
`flash_load_lib: Loading library libflash_pmic.so` and no error, and
`dumpsys media.camera` reports `Has a flash unit: true`.

### Two more things the torch needs

1. **LED classdev permissions.** `QCameraFlash::initFlash()` used to open
   `/sys/class/leds/torch-lightN/brightness` unconditionally.  On this kernel
   that node is `0644 root:root`, so a HAL running as `cameraserver` cannot
   open it for writing, and `setTorchMode()` failed with `-EBUSY`.  The board's
   qpnp-flash driver also registers `led:torch_N` (mode `0666`), which is the
   node the LED actually listens on, so `openFlashNode()` now probes both and
   keeps the first writable one.
2. **SELinux.** Those nodes were falling into the catch-all `sysfs` type, so
   `hal_camera_default` had no write permission.  `file_contexts` now labels
   `/sys/devices/soc/*.qcom,spmi/.../leds` as `sysfs_leds` and
   `hal_camera_default.te` grants `rw_file_perms` on it.  Symptom without this:
   `openFlashNode: No writable flash node found for led 0`.

### `ANDROID_FLASH_MODE` must be echoed in the result metadata

AOSP Camera2 reads `CaptureResult.FLASH_MODE` unconditionally while building the
EXIF block (`ExifUtil.java:166`, `result.get(CaptureResult.FLASH_MODE)`), and
throws `NullPointerException` on the unboxing when the key is absent - the
camera app crashes right after every capture with the photo never written.  The
daemon does not reliably return `CAM_INTF_META_FLASH_MODE`, so the HAL now
always publishes both `ANDROID_FLASH_STATE` and `ANDROID_FLASH_MODE`, falling
back to the last requested value (`gLastFlashMode`).

`FLASH_MODES_MAP` additionally maps `ANDROID_FLASH_MODE_SINGLE` to
`CAM_FLASH_MODE_ON`: `CAM_FLASH_MODE_SINGLE` exists in `cam_types.h` but the
2.11 AEC does not act on it.

### Still-capture strobe needs a synthesised AE precapture trigger

The torch (flashlight tile, `setTorchMode`) works through the sysfs LED node,
but a *still capture* strobe goes through the daemon's AEC, and that path
needs `ANDROID_CONTROL_AE_PRECAPTURE_TRIGGER`.  AOSP Camera2 requests
`FLASH_MODE_SINGLE` with `AE_MODE_ON` and never sends the trigger itself -
it expects the HAL to run the preflash sequence - so the AEC sat at
`preCap=0 / flashSnap=0 / flash_mode=0` and the capture came out as a normal
exposure with the LED dark.

`translateToHalMetadata()` therefore synthesises a `CAM_AEC_TRIGGER_START` for
requests that carry `ANDROID_CONTROL_CAPTURE_INTENT_STILL_CAPTURE` while the
last requested flash mode is not `OFF`.  Preview requests are deliberately
excluded, otherwise the LED would strobe continuously.

Verification is by picture brightness rather than by log, because the AEC
prints `preCap=0` on every preview frame regardless: four captures against a
fixed desk scene measured mean luma 98.1 / 99.5 / 98.2 / 99.6 with the
synthesised trigger, versus 70.7 / 72.7 / 76.6 before it.


## Blob split (see also `proprietary-files.txt`)

Per-board, installed from `vendor/gree/g0245d`:

* `libmmcamera_imx258.so` + the 24 `libchromatix_imx258_*` blocks - **natrium**
  (Xiaomi Mi 5s).  Camera tuning and sensor libraries are never shared between
  boards: a different CMOS needs a different library, so these cannot live in
  `msm8996-common`.
* `libactuator_dw9800w_imx258.so`, `libmmcamera_imx258_cmb200_eeprom.so`,
  `libflash_pmic.so` - **stock G0245D 6.0.1** (the board's exact VCM / EEPROM
  part numbers).  These are 2.2.0 generation; if AF or EEPROM calibration ever
  misbehaves, look here first.

Shared by every msm8996 board, installed from `vendor/gree/msm8996-common`:
the platform modules (`libmmcamera2_{mct,isp,iface,pproc,stats,sensor,imglib}_modules`,
CPP/C2D/VPE, JPEG/QOMX, ...).

## Autofocus: what is real and what is noise

The daemon keeps logging `af_actuator_move_focus: move_lens not requested` and
`actuator_sensitivity: 0.000000` on every frame.  Neither is a fault:

* `move_lens not requested` is what the sensor module prints when CAF asks for a
  zero-step move, i.e. the normal per-frame output of a CAF that sits in its
  `monitor` state with the lens already at the focus peak.
* `actuator_sensitivity` only feeds the lens-sag (gravity) compensation, and the
  chromatix in use ships `Lens Sag Comp Enabled: 0`, so the coefficient is never
  computed.

Proof that the VCM and the AF statistics actually work - force a full sweep from
the stats module, restart the camera session, and watch the lens travel:

```
setprop debug.camera.af_fullsweep 1     # read once, at session start
am force-stop com.android.camera2 && am start -a android.media.action.STILL_IMAGE_CAMERA
setprop debug.camera.af_fullsweep 0
```

Observed on this board: lens 239 -> 399 (far end) -> back to **239**, with
`fv_norm` dropping 97800 -> 51969 at the far end, i.e. the coil moves, the
image really defocuses and the scan returns to the contrast peak.  A static
scene then keeps CAF in `monitor` at 239, which is correct behaviour.

There are two debug props in `libmmcamera2_stats_modules.so` worth knowing:
`debug.camera.af_fullsweep` (full sweep instead of CAF) and
`debug.camera.mf` / `debug.camera.mf_pos` (manual lens position - ignored
unless the client sets `CONTROL_AF_MODE_OFF`, which the AOSP Camera2 app never
does).  Both are read once per session, so a restart is required.

### Kernel `actuator_name[32]` is *not* needed

`libmmcamera2_sensor_modules.so` does issue 236-byte
`VIDIOC_MSM_ACTUATOR_CFG32` ioctls (`0xC0EC56C6`, six sites) while the stock
kernel struct is 204 bytes (`0xC0CC56C6`), so those particular ioctls cannot
match the driver.  The lens still moves, which means this generation of the
daemon drives the VCM over the userspace CCI path rather than through the
actuator subdev.  Do not add the old `actuator_name[32]` kernel patch on top of
this baseline - it changes a path that is currently only exercised as a no-op,
and nothing in the board bring-up depends on it.

## Autofocus: how the trigger path is verified

Earlier notes in this file claimed the HAL "dropped every trigger" because
`translateToHalMetadata()` forwarded `CAM_INTF_META_AF_TRIGGER` only when the
request carried **both** `ANDROID_CONTROL_AF_TRIGGER` and
`ANDROID_CONTROL_AF_TRIGGER_ID`.  That diagnosis was wrong: the AOSP Camera2 app
sends both keys.  What actually happened is that none of the HAL3 logging was
visible, so the trigger looked absent (see the next section).  With logging on,
a single tap produces, on this board:

```
QCamera: <HAL><DBG> translateToHalMetadata: 8782: set focus mode 1      # AUTO
QCamera: <HAL><DBG> translateToHalMetadata: 8934: AfTrigger: 1 AfTriggerID: 1
...
mm-camera: <STATS_AF><HIGH> af_process_frame: af_mode=3, af_state=16, caf_state=2, status=0, trigger_caf=1
mm-camera: <STATS_AF><HIGH> af_process_frame: af_mode=2, af_state=0,  caf_state=0, status=0, trigger_caf=0
mm-camera: <STATS_AF><HIGH> af_process_frame: af_mode=2, af_state=1,  caf_state=0, status=0
mm-camera: <STATS_AF><HIGH> af_process_frame: af_mode=2, af_state=17, caf_state=0, status=3
... (AUTO scan) ...
mm-camera: <STATS_AF><HIGH> af_process_frame: af_mode=3, af_state=1,  caf_state=1   # CAF re-scan
mm-camera: <STATS_AF><HIGH> af_process_frame: af_mode=3, af_state=16, caf_state=2   # monitor/focused
```

i.e. `trigger_caf` flips to 1 for exactly one frame, the AF state machine walks
AUTO -> scan -> done, and control then returns to CAF.  The lens really travels,
sampled per frame while tapping two different distances:

```
tap at near field : 248 -> 175 -> 212 -> 248 -> 284 -> 320 -> 356 -> 320 -> 248 -> 237
tap at far  field : 248 -> 150 -> 188 -> 225 -> 261 -> 297 -> 333 -> 272 -> 248 -> 257
```

Both taps end on a *different* peak, so this is a real focus search on the
tapped ROI and not a fixed full sweep.  A snapshot right after works and lands
at 2880x3840.

Note the app's two different touch paths: on `onCreate`/shutter it sends
`CONTROL_AF_MODE=AUTO` plus `AF_TRIGGER=START`; on a preview tap it sends
`CONTROL_AF_MODE=CONTINUOUS_PICTURE` (7) plus `AF_REGIONS` and lets CAF re-scan.
Both are handled - the tap path is why `caf_state` moves 2 -> 0 -> 1 -> 2 instead
of showing `trigger_caf=1`.

The code change that survived is only a compatibility widening: both the AF and
AE precapture sites used to require the `*_ID` key alongside the trigger, which
drops the trigger for clients that set `CONTROL_AF_TRIGGER` alone (third-party
camera apps, camera1->camera2 shims).  They now accept the trigger on its own
and fall back to id 0.

## HAL3 logging is off by default - turn it on before believing a log

`QCamera2/util/QCameraTrace.h` does `#define CAM_MODULE CAM_HAL_MODULE`, and
`QCamera3HWI.cpp` includes it before `mm_camera_dbg.h`, so every `LOGD()` in the
HAL is routed to `cam_loginfo[CAM_HAL_MODULE]` and gated by
`persist.camera.hal.debug`.  This board ships that property as **0**, which turns
the whole module off (`cam_loginfo[i].level == CAM_GLBL_DBG_NONE` gates
everything, including `persist.camera.global.debug`).  `LOGD` here is the gated
macro and not `ALOGV`, so the format strings are visible in
`strings camera.msm8996.so` while nothing is ever printed - a very convincing
illusion that the code path is not reached.

Working combination for autofocus debugging:

```
setprop persist.camera.hal.debug 5       # translateToHalMetadata / trigger
setprop persist.camera.global.debug 5    # daemon LOW: lens_pos, caf_state
```

`mm_camera_set_dbg_log_properties()` is re-run on every `camera_open`, so
`am force-stop com.android.camera2` + relaunch is enough; no reboot needed.
Stream the log to the host (`adb logcat | grep ...`) instead of `logcat -d`
after the fact - at debug level 5 the ring buffer rotates in a few seconds and
`chatty` expires repeated lines.

For the record, the daemon-side enum seen in `af_process_frame` is not the
Android one: there `af_mode=2` means AUTO and `af_mode=3` means CAF, `af_state=16`
is CAF monitor and `17` is a single-shot scan.

