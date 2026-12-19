# camera_blobs —— 打过补丁的 camera blob 与重做方法

本目录**只放「改过字节」的 blob**。其余相机 blob 全部原样放在
`vendor/gree/{msm8996-common,g0245d}/proprietary/vendor/lib/`，那里的每一个文件都能
用 sha1 与 stock 固件直接对上（见下）。

权威来源只有一个：`Stock/G0245D_HALO_1.2.4_K2_Stable.zip -> system.img`（2019-01-13，
Android 6.0.1）。抽取与核对：

```bash
work/stock-camera/extract-stock-fw.sh      # -> work/stock-fw/（lib, syslib, bin, hw, etc-camera）
work/stock-camera/sync-vendor-blobs.sh     # 报告 vendor 树与 stock 的差异
```

---

## mm-qcamera-daemon

最终文件：`mm-qcamera-daemon`，sha1 `84406a06af51ac1ba71133ae0e61d7120b34bd86`，
32921 B（stock 原版 26252 B，sha1 `a5f1ef2556f994dc309add11efebac74e30d8a59`）。

来源：stock `system.img:/bin/mm-qcamera-daemon`（**注意是 `/system/bin`，不是
`/vendor/bin`**，Android 6 时代 daemon 在系统分区）。

### 两个补丁

1. **socket 目录等长改写**
   `/data/misc/camera/` → `/data/vendor/qcam/`（都是 18 字节，文件偏移 0x4b6e，
   全二进制只出现一次）。这样 daemon 与 HAL 用同一个目录；
   本 ROM 的 sepolicy 已把 `/data/vendor/qcam` 标成 `vendor_camera_data_file`。

   补充：G0245D 的 `/data/misc/camera` 在 Android 11 上其实**仍然可用**
   （实测 `drwxrwx--- cameraserver:camera`，label `camera_data_file`），
   所以这不是被迫的改动，而是为了让 daemon 和源码 HAL 的路径一致。

2. **DT_NEEDED += libshim_mutex.so**
   daemon 在 `CAM_stopisp` 线程上二次销毁同一个 `pthread_mutex_t`，Android 11 的
   bionic 对此直接 abort。`camera_shims/libshim_mutex.c` 把这个调用变成成功返回，
   但**必须真的被加载**：enforcing 下 init 做域转换时 `AT_SECURE=1`，bionic 会
   忽略 `LD_PRELOAD`；`DT_NEEDED` 不受此限制。`patchelf --add-needed` 会把新依赖
   插到 `DT_NEEDED` **最前面**，这正是 interposition 需要的顺序。

### 重做

```bash
work/stock-camera/make-camera-blobs.sh --apply
```

### 验证

```bash
readelf -d device/gree/g0245d/camera_blobs/mm-qcamera-daemon | head -4
# 第一条必须是 (NEEDED) libshim_mutex.so
file device/gree/g0245d/camera_blobs/mm-qcamera-daemon
# ELF 32-bit LSB shared object, ARM, EABI5, interpreter /system/bin/linker
strings -a .../mm-qcamera-daemon | grep qcam     # /data/vendor/qcam/cam_socket%d
```

---

## libmmcamera2_sensor_modules.so

最终文件：`libmmcamera2_sensor_modules.so`，813704 B（字节数与 stock 完全相同），
sha1 `e54ee383c68583b194b157fd6fade0cdaedffa5c`
（stock 原版 sha1 `656693cac4fd4cdde68894d626f3c7a2305323b4`）。

来源：stock `system.img:/vendor/lib/libmmcamera2_sensor_modules.so`。

### 一个补丁：XML 目录等长改写

`/system/etc/camera/` → `/vendor/etc/camera/`（都是 19 字节，文件偏移 `0x47bc4`，
全二进制只出现一次）。

为什么必须改：stock 的 XML 查找是**两段式**，`.rodata` 里两个格式串紧挨着
（相距 101 字节）：

```
"%s%s"  =  "/data/misc/camera/"  +  "msm8996_camera_G0245D.xml"
           ↓ 读失败
" read fail (non-fatal) %s. Trying from system partition"
"%s%s"  =  "/system/etc/camera/" +  "msm8996_camera_G0245D.xml"      ← 实际命中
```

第一段是 stock 留给产线「往 /data 推 XML 覆盖」的钩子，正常必然读失败（文件不存在），
所以真正生效的永远是第二段 `/system/etc/camera/`。

Treble 要求 `/vendor` 自包含、`/system` 不承载 vendor 配置（VTS 直接判 fail），
而本 ROM 的 `/system` 是只读 system-as-root。把 XML 塞进 `/system/etc/camera`
属于典型的越界部署，所以改 blob 侧路径，而不是改安装位置去迁就 blob。

`/vendor/etc/camera` 不需要额外 sepolicy：AOSP `public/domain.te` 已有全局规则

```
allow domain vendor_configs_file:dir  r_dir_perms;
allow domain vendor_configs_file:file { read open getattr map };
```

`/vendor/etc/camera` 走默认的 `vendor_configs_file` 标签，`mm-qcamerad` 天然可读。

### 验证

```bash
strings -a device/gree/g0245d/camera_blobs/libmmcamera2_sensor_modules.so \
    | grep -E '^/(system|vendor)/etc/camera/$'
# 只应打印 /vendor/etc/camera/，不应出现 /system/etc/camera/
```

---

## libmmcamera2_stats_modules.so

最终文件：`libmmcamera2_stats_modules.so`，304808 B（字节数与 stock 完全相同），
sha1 `1d47c5d7be3d007582d52a17131cf28602edc601`
（stock 原版 sha1 `60cf525452f7450402333a26b2cca84e07141b18`）。

来源：stock `system.img:/vendor/lib/libmmcamera2_stats_modules.so`。

full Treble 之前这个模块是「能用」的：它的 `DT_NEEDED` 里有 `libgui.so` 和
`libandroid.so`，两者都不在 `/vendor`，但老构建的 linkerconfig 是 legacy 配置，
`[vendor]` 进程的默认命名空间还能落到 `/system/lib`。开了 `BOARD_VNDK_VERSION`
之后 `[vendor]` 只搜 `/odm`、`/vendor` 加 LLNDK/VNDK，`mm-qcamera-daemon`
一 `dlopen` 这个模块就拿到 `library "libgui.so" not found`，daemon 直接
crash-loop，预览/拍照全灭（logcat 里 `CANNOT LINK EXECUTABLE
"/vendor/bin/mm-qcamera-daemon"` 反复刷）。

### 两个补丁

1. **删掉 `libgui.so` 的 DT_NEEDED**（`patchelf --remove-needed libgui.so`）
   实测这个模块对 libgui 的未定义符号需求是 **0 个**（只是链接期顺手带上的
   SONAME），删掉不影响任何符号解析。

2. **`libandroid.so` → `libcamshim.so`**（12 字节对 12 字节，只出现一次，
   偏移 `0x48d0`，紧随 `libgui.so` 之后）
   模块从这个库里要 15 个符号，全部是 Android 6 NDK 的
   `ALooper_*` / `ASensor*` 一族，正好就是 `shims/camshim.cpp` 编出来的
   `libcamshim.so` 导出的那套桩（返回 NULL / 0 / `ALOOPER_POLL_TIMEOUT`）。
   代价：EIS 拿不到陀螺仪数据（本移植只有后摄，且 leeco 的 msm8996-common 树
   对同族 blob 也是这么处理的）。

### 验证

```bash
LC_ALL=C readelf -d device/gree/g0245d/camera_blobs/libmmcamera2_stats_modules.so \
    | grep NEEDED
# 不应出现 libgui.so；应出现 libcamshim.so
```

`patchelf --remove-needed` 只重写 dynamic 段，不动段布局，文件长度与 stock 一致。

---

## 不再需要的补丁

| 文件 | 曾经的补丁 | 为什么作废 |
| --- | --- | --- |
| `libmmcamera2_q3a_core.so` | `awb_bayer_algo_execute` 除零守卫（sha1 `3f33bb8c`） | 那是给 LeEco 2.11 的 q3a 打的。改用 stock q3a（`1c220951`）后先跑原版；若前摄室内再复现 SIGFPE 再重新评估，patcher 仍在 `work/front-cam-ov8856/patch_q3a_awb_guard.py`。 |
| `libmmcamera_imx258.so` | `patch_pclk.py`：录 StoP 时 pclk 读 0 触发 SIGFPE | 同上，2.11 sensor_modules 的问题。stock 版（sha1 `36109e77`）原样使用。 |
| `libmmcamera_ov8856_cmb199.so` | `convert_cmb199_211.py`：把 2.2.0 `sensor_lib_t` 转成 2.11 布局 | 不再用 2.11 daemon，stock 库（sha1 `242863ad`）直接可用。 |

---

## vendor 树与 stock 的核对基线（2026-12-04）

| 目录 | 相机库数 | 与 stock 字节一致 | 说明 |
| --- | --- | --- | --- |
| `vendor/gree/msm8996-common/proprietary/vendor/lib` | 81 | 80 | 例外：`libmmosal_proprietary.so`（stock 没有，但 WFD 的一组库 NEEDED 它，保留原样） |
| `vendor/gree/g0245d/proprietary/vendor/lib` | 111 | 111 | 全部对齐 |

刻意**没有**换的三个平台库（它们不属于 mm-camera，而是 Adreno 图形栈的依赖，
换回 Android 6 版会拖垮 GLES / Vulkan / C2D）：

    libgsl.so    libCB.so    libOpenCL.so

反向依赖证据：

    libgsl.so    <- eglSubDriverAndroid.so libGLESv1_CM_adreno.so vulkan.msm8996.so
                    librs_adreno.so libC2D2.so libadreno_utils.so libllvm-glnext.so
    libCB.so     <- libgpustats.so librs_adreno.so
    libOpenCL.so <- libfastcvopt.so

---

## XML 部署位置（Treble 合规）

相机 XML 只装 `/vendor/etc/camera`，`/system/etc/camera` 不再承载任何 vendor 配置。
这靠的是上面 `libmmcamera2_sensor_modules.so` 的路径改写，而不是「两处都放一份」。
安装声明在 `device/gree/g0245d/device.mk`（`CAMERA_XMLS` + 单条 `PRODUCT_COPY_FILES`）。
