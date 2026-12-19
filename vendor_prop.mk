#
# Copyright (C) 2026 The LineageOS Project
#
# SPDX-License-Identifier: Apache-2.0
#

# Fingerprint: Goodix GF816M
PRODUCT_PROPERTY_OVERRIDES += \
    ro.hardware.fingerprint=gfp

# Speaker amp: TFA9890 behind Tasha
PRODUCT_PROPERTY_OVERRIDES += \
    ro.config.tfa98xx=1

# Display density: G0245D is 1080p @ 480 dpi (G0215D stock value is 560).
PRODUCT_PROPERTY_OVERRIDES += \
    ro.sf.lcd_density=480

# Radio: follow stock G0245D build.prop (HALO 1.2.4: default_network=10,
# lteOnCdmaDevice=1). With xiaomi's default (20,20, TD-SCDMA in the acq order)
# the modem measures LTE cells but never camps (gsm.network.type=Unknown);
# with 10,10 the PS domain registers HOME on LTE.
PRODUCT_PROPERTY_OVERRIDES += \
    telephony.lteOnCdmaDevice=1 \
    ro.telephony.default_network=10,10
