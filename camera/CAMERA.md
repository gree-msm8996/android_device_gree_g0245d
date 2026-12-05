# G0245D camera board configuration

Everything in this directory is copied to `/vendor/etc/camera/` by
`device/gree/g0245d/device.mk`, and **nowhere else** — `/system/etc/camera`
carries no camera configuration any more (Treble: `/vendor` must be
self-contained, `/system` must not hold vendor config, VTS checks this).

The generic mm-camera platform stack lives in `device/gree/msm8996-common`; only
the parts decided by *this board's* sensor module (CMOS models, tuning data,
EEPROM/actuator/flash parts) belong here.

All four files are **byte-identical to the stock G0245D firmware**
(`Stock/G0245D_HALO_1.2.4_K2_Stable.zip -> system.img`), no hand edits.

| file | sha1 (first 8) | purpose |
|------|----------------|---------|
| `msm8996_camera_G0245D.xml` | `06973f9b` | `CameraModuleConfig` list the daemon parses at start-up: which sensor lib to load, CCI/CSI wiring, actuator/eeprom/flash bindings |
| `imx258_chromatix.xml` | `be1c97a0` | rear tuning: the `libchromatix_imx258_*` blocks for preview/video/snapshot/HFR |
| `ov8856_cmb199_chromatix.xml` | `1e3e0410` | front tuning: `libchromatix_ov8856_cmb199_*` |
| `ov8858_chromatix.xml` | `583c5b03` | alternate front module kept from stock; its probe fails on this board, which is expected and harmless |

## Module names come from the XML, not from us

`libmmcamera2_sensor_modules.so` derives the shared-object name from the XML:

```
<SensorName>imx258</SensorName>                 -> libmmcamera_imx258.so
<ChromatixName>ov8856_cmb199_chromatix</...>    -> libchromatix_ov8856_cmb199_*.so
<ActuatorName>dw9800w_imx258</...>              -> libactuator_dw9800w_imx258.so
<FlashName>pmic</FlashName>                     -> libflash_pmic.so
```

so the vendor tree must carry exactly those names. The bare-name
`libchromatix_ov8856_*.so` set that the earlier coolpad/natrium port shipped is
**unreferenced** by the stock XML and has been removed.

Camera entries in the stock XML:

| CameraId | position | sensor | notes |
| --- | --- | --- | --- |
| 0 | rear | `imx258` | `dw9800w_imx258` VCM, `pmic` flash, `imx258_cmb200` EEPROM |
| 1 | front | `ov8856_cmb199` | `truly_cmb199` EEPROM, fixed focus (no `<ActuatorName>`) |
| 2 | front (alt) | `ov8858` | probe fails on this board |

## XML lookup path inside the stock blob

`libmmcamera2_sensor_modules.so` tries two paths, in order:

```
/data/misc/camera/ + msm8996_camera_G0245D.xml    (production override hook, always empty here)
/system/etc/camera/ + msm8996_camera_G0245D.xml   (was the real one)
```

The second literal is rewritten to `/vendor/etc/camera/` by
`work/stock-camera/make-camera-blobs.sh`; the patched blob lives in
`device/gree/msm8996-common/camera_blobs/` (see its `BLOBS.md`). That is the
*only* reason the XML can live purely in `/vendor`, and the only byte-level
change in any camera blob besides the daemon's socket directory.

`/vendor/etc/camera` needs no extra sepolicy: AOSP `public/domain.te` grants
`allow domain vendor_configs_file:dir r_dir_perms` and
`:file { read open getattr map }`, and the default label for `/vendor/etc` is
`vendor_configs_file`.

## Status

Blob side (task 1 of the migration) is done: pure stock G0245D bytes, zero other
boards, `/system` clean. The remaining blocker is the **HAL**, which is built
from source (`hardware/qcom/camera`, CAF LA.HB.1.3.2-19000-8x96.0) and still
needs its `cam_capability_t` aligned with the 20-byte Gree customization baked
into the stock blobs. See `ROM_HANDOFF2.md` §10.
