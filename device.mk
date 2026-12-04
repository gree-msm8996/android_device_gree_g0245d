#
# Copyright (C) 2026 The LineageOS Project
#
# SPDX-License-Identifier: Apache-2.0
#

# Get non-open-source specific aspects
$(call inherit-product, vendor/gree/g0245d/g0245d-vendor.mk)

# Inherit from gree msm8996-common
$(call inherit-product, device/gree/msm8996-common/msm8996.mk)

# Overlays
DEVICE_PACKAGE_OVERLAYS += \
    $(LOCAL_PATH)/overlay

# First-stage fstab: init reads it from the boot ramdisk before /system exists.
PRODUCT_COPY_FILES += \
    $(LOCAL_PATH)/rootdir/etc/fstab.ramdisk:$(TARGET_COPY_OUT_RAMDISK)/fstab.qcom

# Device init: userspace glue proven working on G0245D (display handoff, USB
# gadget, sensors daemon bring-up, fingerprint dev node). vendor/ueventd.rc is
# installed by msm8996-common's ueventd.qcom.rc module.
PRODUCT_COPY_FILES += \
    $(LOCAL_PATH)/rootdir/etc/init.g0245d.rc:$(TARGET_COPY_OUT_SYSTEM)/etc/init/init.g0245d.rc

# Audio: G0245D platform info and Tasha mixer with TFA9890 speaker routing,
# values proven working on device (sound card msm8996-tasha-mtp-snd-card).
PRODUCT_COPY_FILES += \
    $(LOCAL_PATH)/audio/audio_platform_info.xml:$(TARGET_COPY_OUT_VENDOR)/etc/audio_platform_info.xml \
    $(LOCAL_PATH)/audio/mixer_paths_tasha.xml:$(TARGET_COPY_OUT_VENDOR)/etc/mixer_paths_tasha.xml

# ACDB calibration blocks, TFA9890 container, fingerprint/vendor firmware
# and all other device-specific blobs are declared in
# vendor/gree/g0245d (see extract-files.sh + proprietary-files.txt).

# Camera: the patched mm-qcamera-daemon and the whole mm-camera platform stack
# are not machine-specific, so they are installed from device/gree/msm8996-common
# (msm8996.mk + camera_blobs/BLOBS.md). Only the imx258 sensor side, which is
# CMOS-specific, is declared by this device.
#
# The two camera XMLs are board description, not blobs, so they live here rather
# than in the vendor tree. /vendor/etc/camera is the only path the LeEco sensor
# module probes.
#
# The front sensor library is a *patched* blob, not an extracted one: the stock
# Gree libmmcamera_ov8856_cmb199.so is an mm-camera 2.2.0 build whose sensor_lib_t
# layout the 2.11 daemon cannot parse, so work/front-cam-ov8856/convert_cmb199_211.py
# rewrites it into the 2.11 layout.  Patched blobs live in the device tree and are
# installed from here (same rule as the fingerprint blobs below); the vendor tree
# keeps only extracted files, so this library is deliberately absent from both
# proprietary-files.txt and g0245d-vendor.mk.
#   source:    work/stock-libmmcamera_ov8856_cmb199.so  (md5 a94314df8aa8a0d18662e2c912cff0e8)
#   converter: work/front-cam-ov8856/convert_cmb199_211.py
#   result:    sha1 da7e28ffd5a814fe8a8f379e5b1ec9badd79d70a
#
# 2026-12-04 (session 55): res_info entries (48 bytes each, +0x04 = u16
# line_length_pclk/HTS, +0x06 = u16 frame_length_lines/VTS, +0x08 = u32
# vt_pixel_clk) were all zero in the previous build because an older version of
# the converter explicitly cleared those three fields.  That made the front
# camera feed HTS=VTS=0 to the AFD (anti-flicker) thread, which computes
# fps = pclk / (HTS * VTS) and therefore died with SIGFPE in
# libmmcamera2_stats_modules.so 0xae79 (__aeabi_ldiv0+8), reached from
# isp_handler_module_set_stream_config -> mct_list_traverse on the CAM_MctServ
# thread.  Symptom before the crash: flickering scene, AE hunting, low preview
# frame rate, "cannot connect to camera" afterwards.  The converter now copies
# the table verbatim and asserts HTS/VTS/pclk are non-zero and VTS >= height.
# Stock ov8856 values: 3264x2448 HTS=1932 VTS=2490 vt_pclk=144MHz (29.93 fps),
# 1632x1224 HTS=3744 VTS=1246 (30.87 fps), 1632x1224 HTS=1932 VTS=1246
# (59.82 fps), 1408x792 HTS=1932 VTS=828 (90 fps), 640x480 HTS=1932 VTS=620
# (120 fps) - matching ov8856's real mode list, which confirms the field order.
#
# 2026-12-02 (session 48): sensor_lib_t+0x208 (frame_length_lines, file offset
# 0x3210) is 2490 again instead of 7470.  7470 gives the AEC the exposure it asks
# for but pins the front sensor at ~1.4 fps (2.5 fps in video mode); starting a
# recording then makes Camera3Device::waitUntilDrainedLocked time out after 5s
# (-110), createStream fails with "Device has encountered a serious error", and
# MediaRecorder.start() throws IllegalStateException.  With 2490 the front
# preview runs at 30 fps and recording works (28.29s avc1+mp4a output verified).
# The trade-off is a darker low-light image; dynamic VTS would need daemon work.
#
# The conversion also has to hand the 2.11 daemon a gain-calculating function:
# libmmcamera2_sensor_modules.so only keeps a usable exposure pipeline when
# sensor_lib_t+0x383c8 is non-NULL (it blx's it with (gain, line_count, out,
# unused)); otherwise it falls back to sensor_cmn_calc_exposure, which reads the
# +0x383c4 selector and returns -1 unless that is 1 or 2.  The stock 2.2.0
# library already contains exactly the right routine at 0x6f0 and its argument
# convention matches, so the converter points +0x383c8 at it.  That slot lives in
# .data and therefore has to be run-time relocated: the ELF has no
# R_ARM_RELATIVE for it and .rel.dyn is immediately followed by .rel.plt, so the
# converter retargets the __dso_handle entry (r_offset 0x4000) to 0x3c3d0.
# __dso_handle only ever gets compared for equality by __cxa_atexit/finalize, so
# leaving it unrelocated at its literal 0x4000 is harmless.
#
# The rear imx258 library is patched too, for a different reason: stopping a
# recording makes the daemon die with SIGFPE and throw the video away.
# libmmcamera2_sensor_modules.so's cmd 0x12 handler (calculate_exposure_start_
# timestamp, 0x28298) computes  lines*1e9 / pclk  where pclk is read from the
# per-resolution table entry selected by sensor_lib_params+0x66.  On stop that
# field is reset to -1 ("not selected", 0x23796 movw r0,#0xffff) while
# sensor_fc_process still runs one more time off the SOF, so the lookup lands
# 48 bytes before the table - in zero padding - and pclk reads 0, which raises
# SIGFPE.  work/front-cam-ov8856/patch_pclk.py seeds that single 4-byte slot
# with entry 0's pixel clock; nothing else changes, and -1 keeps its meaning.
#   source:    vendor/gree/g0245d/proprietary/vendor/lib/libmmcamera_imx258.so
#              (sha1 e8e554e2f066a6ce95585af7df34ab85b4ec7493)
#   patcher:   work/front-cam-ov8856/patch_pclk.py
#   result:    sha1 82e22fb401e7d99f4814f224fc2d7128c9f3557e
# Because it replaces a stock blob under the same destination, the stock entry
# is removed from proprietary-files.txt (124) and g0245d-vendor.mk (58);
# otherwise the two copies race and the extracted one may win.
PRODUCT_COPY_FILES += \
    $(LOCAL_PATH)/camera/msm8996_camera.xml:$(TARGET_COPY_OUT_VENDOR)/etc/camera/msm8996_camera.xml \
    $(LOCAL_PATH)/camera/imx258_chromatix.xml:$(TARGET_COPY_OUT_VENDOR)/etc/camera/imx258_chromatix.xml \
    $(LOCAL_PATH)/camera/ov8856_cmb199_chromatix.xml:$(TARGET_COPY_OUT_VENDOR)/etc/camera/ov8856_cmb199_chromatix.xml \
    $(LOCAL_PATH)/camera/libmmcamera_imx258.so:$(TARGET_COPY_OUT_VENDOR)/lib/libmmcamera_imx258.so \
    $(LOCAL_PATH)/camera/libmmcamera_ov8856_cmb199.so:$(TARGET_COPY_OUT_VENDOR)/lib/libmmcamera_ov8856_cmb199.so

# Input
PRODUCT_COPY_FILES += \
    $(LOCAL_PATH)/keylayout/gpio-keys.kl:$(TARGET_COPY_OUT_VENDOR)/usr/keylayout/gpio-keys.kl \
    $(LOCAL_PATH)/keylayout/tiny4412-key.kl:$(TARGET_COPY_OUT_VENDOR)/usr/keylayout/tiny4412-key.kl

# Fingerprint: Goodix GF816M via gx_fpd daemon + legacy fingerprint HAL.
# ALL fingerprint fix content lives in this device tree (fingerprint/):
#   - reverse-patched stock blobs (fingerprint.qcom.so, libfphal.so)
#   - binder_bridge built from source via fingerprint/Android.bp (no prebuilt .so)
#     and linked into fingerprint.qcom.so via DT_NEEDED; a service rc LD_PRELOAD
#     is ineffective once the HAL is launched through init (AT_SECURE=1).
# The vendor tree is kept stock: its two fingerprint blob declarations are
# removed in vendor/gree/g0245d/g0245d-vendor.mk, so the patched copies below
# are the sole source for those destinations.

PRODUCT_PACKAGES += \
    android.hardware.biometrics.fingerprint@2.0-service \
    binder_bridge

PRODUCT_COPY_FILES += \
    $(LOCAL_PATH)/fingerprint/fingerprint.qcom.so:$(TARGET_COPY_OUT_VENDOR)/lib64/hw/fingerprint.qcom.so \
    $(LOCAL_PATH)/fingerprint/libfphal.so:$(TARGET_COPY_OUT_VENDOR)/lib64/libfphal.so

# Telephony: the Qualcomm modem stack (QCRIL + QMI + qmuxd/netmgrd/DSI) lives
# in msm8996-common/radio now; the blobs are installed by the common vendor
# makefile. rild/ holds the older patched QCRIL as history, not installed.
-include device/gree/msm8996-common/radio/radio.mk

# IR blaster: hidl service that drives the Raon controller behind
# /dev/remote_ctrl_dev. The service carries its own VINTF fragment, so the
# device manifest does not need a second IConsumerIr declaration.
PRODUCT_PACKAGES += \
    android.hardware.ir@1.0-service.g0245d

PRODUCT_COPY_FILES += \
    frameworks/native/data/etc/android.hardware.consumerir.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.consumerir.xml

# Vendor properties
-include $(LOCAL_PATH)/vendor_prop.mk
