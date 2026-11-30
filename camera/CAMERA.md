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

## Why `<FlashName>` is absent

The board does have a PMIC flash (PMI8996 `pmi8994_flash0/1`, node
`led_flash0: qcom,camera-flash` inherited from
`msm8996-camera-sensor-mtp.dtsi`).  Keeping `<FlashName>pmic</FlashName>`
breaks the whole camera however:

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

Without the node the daemon skips flash init entirely and the camera works.
The trade-off is that torch / flash-LED is unavailable.  To bring it back a
`libflash_pmic.so` built for the same mm-camera generation as
`vendor/lib/libmmcamera2_sensor_modules.so` is needed (the stock Gree one
reports driver type 3 to the 2.11 flash module).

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
