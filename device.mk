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

# Audio: audio_platform_info.xml / mixer_paths_tasha.xml (Tasha + TFA9890 on
# QUAT_MI2S_RX, values proven on G0245D) are platform-shared and installed by
# device/gree/msm8996-common/msm8996.mk.

# ACDB calibration blocks, TFA9890 container, fingerprint/vendor firmware
# and all other device-specific blobs are declared in
# vendor/gree/g0245d (see extract-files.sh + proprietary-files.txt).

# Camera
#
# 路线：stock G0245D 相机 blob + 源码编译的 CAF camera HAL。
# 不再使用 LeEco mm-camera 2.11 的 daemon / 模块，也不再使用从 natrium /
# coolpad 移植来的 imx258 / ov8856 CMOS 库。
#
# 边界划分：
#   HAL（camera.msm8996 + libmmcamera_interface + libmmjpeg_interface）
#       —— 源码，见 hardware/qcom/camera，要针对 stock blob 的 ABI 改
#   daemon + 它 dlopen 的 mm-camera 模块
#       —— stock G0245D Android 6 blob，放在 vendor/gree 与
#          device/gree/g0245d/camera_blobs
#   板级描述（本文件）
#       —— 只装 XML，不装库
#
# 全部 blob 的权威来源是 Stock/G0245D_HALO_1.2.4_K2_Stable.zip -> system.img，
# 抽取与核对脚本：work/stock-camera/{extract-stock-fw,sync-vendor-blobs}.sh。
# 2026-12-04 核对结果：vendor 树原来 144 个相机库里 133 个不是 stock 那一代
# （msm8996-common 83/91 不同、7 个 stock 根本没有；g0245d 50/53 不同），
# 已整批替换为 stock 字节。
#
# XML 全部只装 /vendor/etc/camera（不再往 /system 塞）。
#
# stock libmmcamera2_sensor_modules.so 的 XML 查找是两段式，两个 .rodata 字面量
# 相距 101 字节：
#     "%s%s" = "/data/misc/camera/"           + "msm8996_camera_G0245D.xml"
#     读失败 → " read fail (non-fatal) %s. Trying from system partition"
#     "%s%s" = "/system/etc/camera/"          + "msm8996_camera_G0245D.xml"
# 第一段是 stock 留的覆盖钩子，正常必然失败（文件不存在）；真正生效的是第二段。
# Treble 要求 /vendor 自包含、/system 不承载 vendor 配置（VTS 会判 fail），所以
# 第二段已在 camera_blobs/libmmcamera2_sensor_modules.so 里等长改写成
# "/vendor/etc/camera/"（19 -> 19 字节，仅此一处），XML 因此只装 vendor。
# /vendor/etc/camera 走 AOSP 默认 vendor_configs_file 标签，
# public/domain.te 已有 `allow domain vendor_configs_file:dir r_dir_perms` 与
# `:file { read open getattr map }`，mm-qcamerad 无需额外 sepolicy。
#
# 内容是 stock 原版：CameraId 0 = imx258 后摄（dw9800w_imx258 马达 + pmic 闪光灯
# + imx258_cmb200 EEPROM），CameraId 2 = ov8856_cmb199 前摄（truly_cmb199 EEPROM），
# 另有一份 ov8858 备选块（probe 会失败，属正常）。
#
# chromatix 库名由 tuning XML 内部的 <ChromatixName> 决定，stock XML 里写的是
# ov8856_cmb199_*，因此 vendor 树里带的是 libchromatix_ov8856_cmb199_*.so；
# 早期 2.11 方案用的裸名 libchromatix_ov8856_*.so（coolpad 移植）已全部移除。
CAMERA_XMLS := \
    msm8996_camera_G0245D.xml \
    imx258_chromatix.xml \
    ov8856_cmb199_chromatix.xml \
    ov8858_chromatix.xml

PRODUCT_COPY_FILES += \
    $(foreach f,$(CAMERA_XMLS),$(LOCAL_PATH)/camera/$(f):$(TARGET_COPY_OUT_VENDOR)/etc/camera/$(f))

# Patched camera blobs (model-specific: XML literal is msm8996_camera_G0245D.xml,
# daemon/stats are the G0245D stock builds). Docs: camera_blobs/BLOBS.md.
PRODUCT_COPY_FILES += \
    $(LOCAL_PATH)/camera_blobs/mm-qcamera-daemon:$(TARGET_COPY_OUT_VENDOR)/bin/mm-qcamera-daemon \
    $(LOCAL_PATH)/camera_blobs/libmmcamera2_sensor_modules.so:$(TARGET_COPY_OUT_VENDOR)/lib/libmmcamera2_sensor_modules.so \
    $(LOCAL_PATH)/camera_blobs/libmmcamera2_stats_modules.so:$(TARGET_COPY_OUT_VENDOR)/lib/libmmcamera2_stats_modules.so

# Patched gx_fpd (DT_NEEDED += libshim_binder.so). Docs: treble_blobs/BLOBS.md.
PRODUCT_COPY_FILES += \
    $(LOCAL_PATH)/treble_blobs/gx_fpd:$(TARGET_COPY_OUT_VENDOR)/bin/gx_fpd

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
#   - libfpservice.so with is_screen_on() -> `mov w0,#1 ; ret` (8 bytes at the
#     exported entry, rest of the file byte-identical). That stub is what made
#     the lock screen unlock crash gx_fpd: it looks up "power" on vndbinder,
#     fails under full Treble, then still calls through the NULL proxy. See
#     fingerprint/BLOBS.md and work/fp_tool/make-libfpservice.py.
# The vendor tree is kept stock: the fingerprint blob declarations for the
# destinations below are removed in vendor/gree/g0245d/g0245d-vendor.mk, so the
# patched copies here are the sole install source for them.

PRODUCT_PACKAGES += \
    android.hardware.biometrics.fingerprint@2.0-service \
    binder_bridge

PRODUCT_COPY_FILES += \
    $(LOCAL_PATH)/fingerprint/fingerprint.qcom.so:$(TARGET_COPY_OUT_VENDOR)/lib64/hw/fingerprint.qcom.so \
    $(LOCAL_PATH)/fingerprint/libfphal.so:$(TARGET_COPY_OUT_VENDOR)/lib64/libfphal.so \
    $(LOCAL_PATH)/fingerprint/libfpservice.so:$(TARGET_COPY_OUT_VENDOR)/lib64/libfpservice.so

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
