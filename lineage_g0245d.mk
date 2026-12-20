#
# Copyright (C) 2026 The LineageOS Project
#
# SPDX-License-Identifier: Apache-2.0
#

# Inherit from g0245d device
$(call inherit-product, device/gree/g0245d/device.mk)

# GREE bring-up: force USB debugging / no adb auth by default.
WITH_ADB_INSECURE := true

# Inherit some common Lineage stuff.
$(call inherit-product, vendor/lineage/config/common_full_phone.mk)

# GREE bring-up: force USB debugging / no adb auth by default.
WITH_ADB_INSECURE := true

# Device identifier. This must come after all inclusions.
PRODUCT_NAME := lineage_g0245d
PRODUCT_DEVICE := g0245d
PRODUCT_BRAND := Gree
PRODUCT_MODEL := G0245D
PRODUCT_MANUFACTURER := Gree

# Stock identity: G0245D_HALO_1.2.4_K2_Stable (Android 6.0.1, 2019-01-13),
# verified against stock /system/build.prop (ro.build.fingerprint).
PRODUCT_BUILD_PROP_OVERRIDES += \
    BuildDesc="G0245D-user 6.0.1 MMB29M 5b20332 dev-keys"

BUILD_FINGERPRINT := "GREE/G0245D/G0245D:6.0.1/MMB29M/5b20332:user/dev-keys"

TARGET_VENDOR := gree

# Display: 1080p panel, stock density 480 (g0215d is 1440p/560).
TARGET_SCREEN_HEIGHT := 1920
TARGET_SCREEN_WIDTH := 1080
PRODUCT_AAPT_CONFIG := normal
PRODUCT_AAPT_PREF_CONFIG := xxhdpi
