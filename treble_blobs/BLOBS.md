# g0245d treble_blobs —— 机型专属 gx_fpd 补丁

---

## gx_fpd

最终文件：`gx_fpd`，139137 B（stock 原版 138729 B），sha1 `ee3f3611f013a7fe9c2187e113f1faca6c0efdb7`。

来源：`vendor/gree/g0245d/proprietary/vendor/bin/gx_fpd`（Goodix GF816M 指纹 daemon，
A6 时代 blob 集）。

### 补丁：DT_NEEDED += libshim_binder.so

开机报：

```
CANNOT LINK EXECUTABLE "/vendor/bin/gx_fpd": cannot locate symbol
"_ZN7android22checkCallingPermissionERKNS_8String16E" referenced by
"/vendor/lib64/libfpservice.so"
```

`android::checkCallingPermission(const String16&)` 在 A11 里还在
（`frameworks/native/libs/binder/IServiceManager.cpp:124`），但两个 libbinder 不一样：

| 文件 | 是否导出 |
| --- | --- |
| `/system/lib64/libbinder.so` | 有 |
| `/apex/com.android.vndk.v30/lib64/libbinder.so` | 没有 |

vendor 进程现在只链 vndk 那份。`shims/libshim_binder.cpp` 导出同名符号把这一层判成通过
（谁能连 gx_fpd 的 binder 服务由 SELinux 决定，policy 在
`sepolicy/` 里是完整的）；VNDK 版 libbinder 也不导出 `checkPermission()` /
`IPermissionController`，没法转调真正的实现，所以只能这样降级。

**加载方式**：`patchelf --add-needed libshim_binder.so`（插在 DT_NEEDED 最前面）。
不能用 LD_PRELOAD —— init 做域转换时 `AT_SECURE=1`，bionic 会忽略。

### 验证

```bash
LC_ALL=C readelf -d device/gree/g0245d/treble_blobs/gx_fpd | grep NEEDED | head -2
# 第一条必须是 libshim_binder.so
adb shell getprop init.svc.vendor.gx_fpd      # 应为 running
```


