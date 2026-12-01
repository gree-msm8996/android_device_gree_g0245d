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
#   result:    sha1 68a501905c9aa9e292e0aba9f296884be3a0a77d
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
PRODUCT_COPY_FILES += \
    $(LOCAL_PATH)/camera/msm8996_camera.xml:$(TARGET_COPY_OUT_VENDOR)/etc/camera/msm8996_camera.xml \
    $(LOCAL_PATH)/camera/imx258_chromatix.xml:$(TARGET_COPY_OUT_VENDOR)/etc/camera/imx258_chromatix.xml \
    $(LOCAL_PATH)/camera/ov8856_cmb199_chromatix.xml:$(TARGET_COPY_OUT_VENDOR)/etc/camera/ov8856_cmb199_chromatix.xml \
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
