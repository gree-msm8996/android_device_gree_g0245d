#!/usr/bin/env python3
"""
cmb199 (2.2.0) sensor_lib_t -> LeEco 2.11 sensor_lib_t 转换器
基于反向工程结论:
- probe 层 (0x000-0x1bc) 两代相同
- 8 个固定 settings 块: 2.2.0 @0x2EC+0x100*k (size@+0xF0) -> 2.11 @0x320+0x330*k (size@+0x320)
- test_pattern[i]: 2.2.0 @0xAF0+0x104*i, cnt byte @0x1104 -> 2.11 @0x1FD4+0x334*i, cnt byte @0x3308
- init_settings_array[i]: 2.2.0 @0x1420+0x2010*i, cnt u32 @0x1B4F0 -> 2.11 @0x3CB4+0x2010*i, cnt @0x1DD84
- res_settings_array[i]: 2.2.0 @0x1B4F4+0x2010*i, cnt u32 @0x355C4 -> 2.11 @0x1DD88+0x2010*i, cnt @0x37E58
- res_info[48B/i]: 2.2.0 @0x355C8 (cnt 后) -> 2.11 @0x37E5C
- out_info[0x34B/i]: 2.2.0 @0x3583C (cnt @0x35838) -> 2.11 @0x380D0 (cnt @0x380CC)
- 条目格式: {u16 addr, u16 data, u16 delay, u16 pad} == {u16,u16,u32} (delay<0x10000, pad=0)
"""
import os, struct, sys

# 输入: stock Gree 2.2.0 ov8856 库。默认用仓库内留存的副本 (md5 a94314df),
# 可用环境变量 SRC= 覆盖 (早前的解包路径是 /tmp/stockcam/libmmcamera_ov8856_cmb199.so)。
SRC = os.environ.get(
    'SRC',
    os.path.join(os.path.dirname(os.path.abspath(__file__)), '..',
                 'stock-libmmcamera_ov8856_cmb199.so'))
SRC = os.path.normpath(SRC)
DST = sys.argv[1] if len(sys.argv) > 1 else '/tmp/ov8856_cmb199_211.so'
BASE = 0x4008
STRUCT_END = 0x36A00   # 仅覆盖 cmb199 旧 2.2.0 结构区 (旧 out_info 止于 VA 0x368F3)
TAIL_OFF = 0x38200     # 文件偏移: 新结构止于 0x3816D; 此处之后(含 .data 尾部全局变量/
                       # .comment/.ARM.attributes/.shstrtab/section headers)全部从
                       # stock 原样恢复 -- Android 11 linker 会校验 section header
                       # (".dynamic section header was not found"), 清零会导致 dlopen 失败

data = bytearray(open(SRC, 'rb').read())
e_phoff = struct.unpack_from('<I', data, 0x1c)[0]
L = []
for i in range(struct.unpack_from('<H', data, 0x2c)[0]):
    o = e_phoff + i*32
    p_type, p_offset, p_vaddr, _, p_filesz = struct.unpack_from('<5I', data, o)
    if p_type == 1:
        L.append((p_vaddr, p_offset, p_filesz))
def va2off(va):
    for v, o, s in L:
        if v <= va < v+s:
            return o + (va - v)
    raise ValueError('bad va 0x%x' % va)
def rd(va, n):
    o = va2off(va)
    return bytes(data[o:o+n])
def wr(va, b):
    o = va2off(va)
    data[o:o+len(b)] = b
def w32(va, v):
    wr(va, struct.pack('<I', v))
def w16(va, v):
    wr(va, struct.pack('<H', v))

def getsize_orig(off, maxn):
    """从备份 orig 中扫描 8 字节条目直到全零条目 (off 为结构内偏移)"""
    for i in range(maxn):
        a, d, de, p = struct.unpack_from('<HHHH', orig, off + i*8)
        if a == 0 and d == 0 and de == 0 and p == 0:
            return i
    return -1

# ---------- 1. 备份原始结构 ----------
orig = rd(BASE, STRUCT_END)

# ---------- 2. 清零整个结构区 ----------
wr(BASE, b'\x00' * STRUCT_END)

# ---------- 3. probe 层原样拷回 (0x000-0x1bc) ----------
wr(BASE, orig[0x000:0x1bc])

# ---------- 4. misc 字段语义映射 ----------
def cp(dst_off, src_off, n):
    wr(BASE + dst_off, orig[src_off:src_off + n])

# probe 尾部字段 + gain/exp 寄存器表 (两代同偏移 0x1bc-0x1e0)
cp(0x1bc, 0x1bc, 0x24)

# ---- 4b. 曝光寄存器地址三连的 2.2.0 -> 2.11 迁移 ----
# 2.2.0 在 +0x1d8/+0x1da 处紧排 {0x3500, 0x3508} (u16 x2); 2.11 把第二个挪到
# +0x1dc (4 字节步长, 中间 +0x1da 为 0)。daemon 的
# sensor_cmn_lib_fill_exposure 用 ldrh 读 +0x1d6 / +0x1d8 / +0x1dc 三个
# 寄存器地址 (ov8865 原生 = 0x380e / 0x3500 / 0x3508)。原样拷贝会让
# +0x1dc 保持 stock 的 0 -> 写出 "Addr: 0x0" 这类非法寄存器。
_3508 = struct.unpack_from('<H', orig, 0x1da)[0]
w16(BASE + 0x1dc, _3508)
w16(BASE + 0x1da, 0)
# 三个 float (1.0, 15.0, 15.0): src 0x1e0-0x1ec -> dst 0x1ec-0x1f8
cp(0x1ec, 0x1e0, 0x0c)
# 0xfffa 标量: src 0x1ec -> dst 0x208
cp(0x208, 0x1ec, 4)
# {2,2},2,1.1f,2,extra-float: src 0x1f0-0x204 -> dst 0x224-0x238
cp(0x224, 0x1f0, 0x14)
# max dims: stock 2.2.0 在此写的是 crop 后 dims {2592,1944}, 但 ov8856
# full 分辨率是 3264x2448。daemon / QCamera HAL 用这个字段做
# active_array 合法性校验, 错值会触发 "invalid input: active_array
# [2592,1944], sensor size [3264,2448]" -> AWB 用未初始化 active array
# 做 divisor -> SIGFPE。必须手工覆盖为真实 full 分辨率。
w32(BASE + 0x238, 3264)
w32(BASE + 0x23c, 2448)
# 保留 cp 原有的 crop/black-level 等其他字段不变
cp(0x240, 0x20c, 0x08)
cp(0x248, 0x214, 0x0c)
cp(0x254, 0x220, 0x08)
# pre-start count: src 0x2e8 -> dst 0x31c
cp(0x31c, 0x2e8, 4)

# ---------- 5. 8 个固定 settings 块 ----------
FIXED = ['start', 'stop', 'groupon', 'groupoff', 'emb_en', 'emb_dis', 'aec_en', 'aec_dis']
for k in range(8):
    src_blk = BASE + 0x2ec + 0x100*k
    dst_blk = BASE + 0x320 + 0x330*k
    n = getsize_orig(0x2ec + 0x100*k, 30)
    if n < 0:
        print('WARN: fixed block %s 未找到终结符' % FIXED[k])
        n = 30
    if n:
        wr(dst_blk, orig[0x2ec + 0x100*k : 0x2ec + 0x100*k + n*8])
    w16(dst_blk + 0x320, n)
    # 2.11 每块尾部元数据 {u16 size, u32 addr_type, u32 data_type, u16 delay}
    # (sensor_write_i2c_setting_array 0x24ac9 读 +0x320/+0x324/+0x328/+0x32c)。
    # 原生 2.11 库 (natrium imx258 / leeco ov8865) 这 8 块恒为 {0,2,1,0};
    # 转换器只写 size 会让 addr_type/data_type = 0 -> sensor_sdk_util 判非法
    # -> STREAMON 时 sensor_write_i2c_setting_array 返回 -EBADE。ov8856 16-bit
    # 寄存器地址 + 8-bit 数据 -> WORD(2)/BYTE(1)。
    w32(dst_blk + 0x324, 2)   # MSM_SENSOR_I2C_TYPE_WORD
    w32(dst_blk + 0x328, 1)   # MSM_SENSOR_I2C_TYPE_BYTE
    w16(dst_blk + 0x32c, 0)   # delay
    print('fixed %-8s size=%d  dst=+0x%x addr_type=2 data_type=1' % (FIXED[k], n, 0x320 + 0x330*k))

# ---------- 6. test_pattern ----------
tp_cnt = struct.unpack_from('<B', orig, 0x1104)[0]
w16(BASE + 0x3308, tp_cnt)   # 2.11 读 byte, 但写 word 不破坏 (3309-330a 属其他表, 置0保留)
w32(BASE + 0x3308, tp_cnt)   # 直接写 word: byte=cnt, 其余 0
for i in range(tp_cnt):
    src_blk = BASE + 0xaf0 + 0x104*i
    dst_blk = BASE + 0x1fd4 + 0x334*i
    n = getsize_orig(0xaf0 + 0x104*i, 30)
    if n:
        wr(dst_blk, orig[0xaf0 + 0x104*i : 0xaf0 + 0x104*i + n*8])
    w16(dst_blk + 0x320, n)
    # 同固定块: 尾部元数据必须给全 (ov8865 原生此三块 data_type=1, imx258=2;
    # ov8856 8-bit 数据 -> 1)
    w32(dst_blk + 0x324, 2)
    w32(dst_blk + 0x328, 1)
    w16(dst_blk + 0x32c, 0)
    print('test_pattern[%d] size=%d addr_type=2 data_type=1' % (i, n))

# ---------- 7. init_settings_array ----------
init_cnt = struct.unpack_from('<I', orig, 0x1B4F0)[0]
w32(BASE + 0x1DD84, init_cnt)
for i in range(init_cnt):
    src_blk = BASE + 0x1420 + 0x2010*i
    dst_blk = BASE + 0x3CB4 + 0x2010*i
    n = getsize_orig(0x1420 + 0x2010*i, 1024)
    if n < 0:
        print('WARN: init[%d] 无终结符' % i); n = 1024
    if n:
        wr(dst_blk, orig[0x1420 + 0x2010*i : 0x1420 + 0x2010*i + n*8])
    w16(dst_blk + 0x2000, n)
    # 2.11 sensor_lib_t 每序列尾部元数据 (V4L2 VIDIOC_MSM_SENSOR_CFG /
    # msm_camera_i2c_reg_setting 的来源, daemon write_i2c_init_res_setting_array
    # 0x2479c 直接读): +0x2004 = addr_type (ov8856 16-bit reg addr -> WORD=2),
    # +0x2008 = data_type (8-bit data -> BYTE=1)。leeco ov8865 / natrium imx258
    # 原生库该处均为 {2,1}; 缺省 0 会触发 sensor_sdk_util "Invalid addr_type=0"
    # 且内核 CCI 拒绝 -> sensor_write_i2c_init_res_setting_array rc=-5。
    w32(dst_blk + 0x2004, 2)   # MSM_CAMERA_I2C_WORD_ADDR
    w32(dst_blk + 0x2008, 1)   # MSM_CAMERA_I2C_BYTE_DATA
    print('init[%d] size=%d addr_type=2 data_type=1' % (i, n))

# ---------- 7b. 恢复文件尾部 (必须先于所有 >TAIL_OFF 的写入!) ----------
# section headers / shstrtab / .data 尾部从 stock 原样恢复 -- Android 11 linker
# 会校验 section header (".dynamic section header was not found")。
# 注意: res_settings 计数(+0x37E58)/res_info(+0x37E5C)/out_info(+0x380CC) 的
# 2.11 目标区文件偏移 (0x3AE60/0x3B0D4) 都在 TAIL_OFF=0x38200 之上, 若先写后恢复
# 会被 stock 零值覆盖 -- 2.11 daemon cmd1 校验 [lib+0x380cc]!=0, 被清零会导致
# capability 填充直接失败 -> 前摄 facing=BACK/orientation=0 (2026-12-01 实测根因)。
stock = open(SRC, 'rb').read()
data[TAIL_OFF:] = stock[TAIL_OFF:]
print('tail restored: file 0x%x..0x%x from stock' % (TAIL_OFF, len(data)))

# ---------- 8. res_settings_array ----------
res_cnt = struct.unpack_from('<I', orig, 0x355C4)[0]
w32(BASE + 0x37E58, res_cnt)
for i in range(res_cnt):
    src_blk = BASE + 0x1B4F4 + 0x2010*i
    dst_blk = BASE + 0x1DD88 + 0x2010*i
    n = getsize_orig(0x1B4F4 + 0x2010*i, 1024)
    if n < 0:
        print('WARN: res[%d] 无终结符' % i); n = 1024
    if n:
        wr(dst_blk, orig[0x1B4F4 + 0x2010*i : 0x1B4F4 + 0x2010*i + n*8])
    w16(dst_blk + 0x2000, n)
    # 同 init[i]: +0x2004 addr_type=WORD, +0x2008 data_type=BYTE
    w32(dst_blk + 0x2004, 2)
    w32(dst_blk + 0x2008, 1)
    print('res[%d] size=%d addr_type=2 data_type=1' % (i, n))

# ---------- 10. res_info ----------
wr(BASE + 0x37E5C, orig[0x355C8 : 0x355C8 + res_cnt*0x30])
print('res_info: %d entries copied' % res_cnt)

# ---------- 10b. 不强制隐藏 mode 1-4 ----------
# 之前版本把 mode 1-4 强制改成 1x1 会导致 daemon 在某些时刻尝试切换
# 到小分辨率模式做 preview，AWB 在 1x1 的 Bayer stats 上跑 → stats buffer
# 全零 → awb_bayer_algo_execute 除零 SIGFPE。
# 保留 stock 真实分辨率 (1632x1224 / 1408x792 / 640x480 等), daemon 会
# 根据 stream requirement 选最合适的 mode (通常会选 mode 0 全分辨率)。

# ---------- 11. out_info ----------
oi_cnt = struct.unpack_from('<I', orig, 0x35838)[0]
w32(BASE + 0x380CC, oi_cnt)
wr(BASE + 0x380D0, orig[0x3583C : 0x3583C + oi_cnt*0x34])
print('out_info: %d entries copied' % oi_cnt)

# ---------- 12. output_format (sensor_lib_t+0x1c0) ----------
# daemon cmd 0xa 读此字段打印 "output_format 0/1" (0=BAYER 1=YUV), 2.11 流程
# 中 iface 的 find_primary_cid 依赖它选 CID: ov8856 是 BAYER sensor 且流格式
# 全是 RAW, 写 1(YUV) 会让 iface 找不到 primary CID -> pproc sink 端口
# (PPROC_PORT_TYPE_PARM) 全部拒收 -> mct link failed -> 预览流无法建立。
# 后摄 imx258 原生库此值为 0。camera facing 由 XML <Position>FRONT</Position>
# 提供, 不依赖此字段 (实测)。
w32(BASE + 0x1c0, 0)   # ov8856 = BAYER
print('output_format: BAYER (0) written to +0x1c0')

# ---------- 13. slave_info 字段修复 (2026-12-02 根因) ----------
# 1.x 的 +0xa0..+0xb4 区语义与 2.11 不同且 stock 恒零; 2.11 daemon 在
# sensor_write_i2c_init_res_setting_array (module_sensor.c 行 530) 路径上读
# [lib+0xac] 作 i2c addr_type, 0 = 无效 -> init 写直接 return -5 ->
# offload_init_config 失败 -> module_sensor_query_mod fatal ->
# capability 从未填充 (BACK/0)。对照 natrium imx258 / leeco ov8865 (均 init
# 成功) 该区统一为 {0xa0=1, 0xa4=1, 0xa8=0, 0xac=2(WORD), 0xb0=1}。
# ov8856 寄存器地址 16-bit (init 序列 0x0103/0x0302), WORD_ADDR=2 正确。
for off, val in ((0xa0,1),(0xa4,1),(0xa8,0),(0xac,2),(0xb0,1)):
    w32(BASE + off, val)
print('slave_info: camera_id=1 addr_type=2(WORD) written (0xa0..0xb0)')

# ---------- 14. expose type (sensor_lib_t+0x383c0) ----------
# sensor_cmn_lib_fill_exposure 入口读 [lib+0x383c0] 选曝光填充实现:
#   1 = 2 字节积分时间 (sensor_fill_exposure_array_2b_int_time)
#   2 = 另一路 (0x2c95a)      3 = 空实现直接返回 0
#   其它 -> log "Not a valid argument" (行 482) 并返回 -1
# 该字段在原生 2.11 库里由 sensor lib 自身代码在 open 时写入 (文件里恒为 0),
# 2.2.0 stock 库的写落点按旧布局 -> 2.11 偏移恒 0 -> STREAMON 时 exp_gain.size=0
# -> sensor_write_i2c_setting_array failed -> VIDIOC_STREAMON errno 14。
# ov8856 曝光寄存器 0x3501/0x3502 为 2 字节积分时间 -> 取 1 (实测此值后
# fill_exposure 正常产出 0x3208 g 帧长与增益写序列)。
# 必须在 7b 的 stock 尾部恢复之后写, 否则被覆盖。
w32(BASE + 0x383c0, 1)
print('exposure type: 2-byte int time (1) written to +0x383c0')

# ---------- 15. frame_length_lines (sensor_lib_t+0x208) ----------
# sensor_fill_exposure_array_2b_int_time 每帧都用这个字段的值覆盖
# 0x380E/0x380F (VTS), 并把 AE 请求的 line_count 钳到它上面。2.2.0 stock 在这个
# 偏移上放的是别的字段, 原样搬过来是 0xFFFA -> VTS=65530 -> 单帧 0.88s ->
# sensor_get_cur_fps 只有 1.14。实测 0xFFFA/0x6900/0x09BA 三档, fps 分别
# 1.14 / 2.78 / 30.00, 确认这就是帧长字段。
#
# 取值的依据不是「模式 VTS」, 而是 **AEC 的上限**:
#   本模式的 res_settings 写 0x380E/0x380F = 0x09BA (2490), 但 chromatix 里 AEC 的
#   max_line_count 是 7470 (= 3 x 2490), 暗光下 AE 一定申请满 7470 行。daemon 会把
#   这个申请钳到本字段, 于是:
#     本字段 2490 -> 实际曝光 2490 -> 画面比 AE 以为的暗 3 倍, 而 AE 认为自己已经
#                   到顶不再加增益 -> 拍照 mean 1.5 (几乎全黑), fps 30
#     本字段 7470 -> 实际曝光 7470 -> 与 AE 的模型一致 -> 拍照 mean 10.0, fps 10
#     本字段 >= 7470 都得到同样的曝光, 只是帧长更长、fps 更低
#   所以 2026-12-01 之前取 7470: 既不钳 AE, 又是能满足它的最短帧长。
#
# 2026-12-02 改回 2490 (会话48): 7470 在暗光下实测只有 1.4 fps (录像模式 2.5 fps),
# 而不是按 2490 行 @30fps 推算的 10 fps。帧慢导致录像启动时 Camera2Client 停流、
# Camera3Device::waitUntilDrainedLocked 等 5 秒超时 (-110), 紧接着 createStream
# 报 "Device has encountered a serious error", MediaRecorder.start() 抛
# IllegalStateException, 前摄录像 100% 失败。改成 2490 后实测 30 fps, 前摄录像
# 正常写出 28 秒 avc1+mp4a 文件。代价: 暗光下曝光仍被钳到 2490, 画面比 AEC
# 模型暗约 3 倍 —— 用录像可用性换亮度。理想解法是让 daemon 使用 AE 自己算出的
# fll (动态 VTS), 那是 daemon 侧的事, 这里做不到。
w32(BASE + 0x208, 2490)
print('frame_length_lines: 2490 (mode VTS, keeps 30 fps so video recording works) written to +0x208')

# ---------- 16. 增益换算函数 (sensor_lib_t+0x383c8) ----------
# daemon 侧 libmmcamera2_sensor_modules.so 在 0x2344A 有个守卫, 决定谁来把
# AE 请求的 real_gain 换算成寄存器值:
#   [+0x383c4] != 0            -> daemon 通用实现 sensor_cmn_calc_exposure
#   [+0x383c8] == 0            -> 同上
#   否则 blx [+0x383c8], 入参 (r0=gain float, r1=line_count, r2=out, r3=s17 float)
# 通用实现只看 +0x383c4: 1=smia 模型, 2=什么都不做返回 0, 其它(含 0)=-1。
# 我们 +0x383c4=0 -> 恒 -1 -> out 全 0 -> 0x3508=0x00 (传感器停在 1x)、
# ISP 数字增益打 0.000 -> 前摄极暗 (cur_luma 0.5, 目标 33.6)。
#
# 2.2.0 stock 库里自带这个函数 (0x6F0, calc_exposure), 算法:
#   t = clamp(gain, 1.0, 15.5);  out[0x00] = (u16)(t*256)   -> 0x3508/0x3509
#   reg = clamp(out[0x00], 0x80, 0x7c0); out[0x10] = reg/128 (模拟增益)
#   out[0x04] = line_count; out[0x08] = 传感器数字增益*256
#   out[0x14] = 传感器数字增益; out[0x18] = ISP 数字增益
# 它的入参约定与 daemon 的调用完全一致 (daemon 传的 r3 它不看), 直接把
# +0x383c8 指过去就够, 不需要 trampoline。
#
# 坑1: 这个槽在 .data, 必须是**运行时重定位过**的指针 (base+0x6F0)。
#      直接写 0x6F1 会被当绝对地址 blx -> SIGSEGV fault addr 0x6f0 (实测)。
# 坑2: stock 文件里没有指向它的 R_ARM_RELATIVE, 而 .rel.dyn 后面紧贴
#      .rel.plt, 加不了表项。做法是把 __dso_handle 那条 (r_offset=0x4000)
#      改指到 0x3C3D0。__dso_handle 对 __cxa_atexit/finalize 只是个不透明
#      句柄, 失去重定位后恒为 0x4000, 仍非 0、仍自洽 —— 实测前摄正常出图,
#      前后摄来回切 daemon 不掉 (pid 不变)。
GAIN_FN = 0x6F1                       # calc_exposure 0x6F0 | Thumb bit
GAIN_SLOT = BASE + 0x383c8            # VA 0x3C3D0
w32(GAIN_SLOT, GAIN_FN)
w32(BASE + 0x383c4, 0)                # 保持 daemon 通用实现不被选中

# 在 .dynamic 里定位 DT_REL, 把指向 __dso_handle 的那条改指 target
_e = struct.unpack_from('<I', data, 0x1c)[0]
dyn_off = dyn_sz = None
for _i in range(struct.unpack_from('<H', data, 0x2c)[0]):
    _o = _e + _i*32
    _t, _po, _pv, _pa, _pf, _pm = struct.unpack_from('<6I', data, _o)
    if _t == 2:
        dyn_off, dyn_sz = _po, _pf
dt_rel = dt_relsz = dt_relent = None
for _i in range(dyn_sz // 8):
    _tag, _val = struct.unpack_from('<II', data, dyn_off + _i*8)
    if _tag == 0:
        break
    if _tag == 17:   dt_rel = _val
    elif _tag == 18: dt_relsz = _val
    elif _tag == 19: dt_relent = _val
assert dt_rel and dt_relent == 8, (dt_rel, dt_relent)
_rel_off = va2off(dt_rel)
_relocated = False
for _i in range(dt_relsz // 8):
    _o = _rel_off + _i*8
    _r_offset, _r_info = struct.unpack_from('<II', data, _o)
    if _r_offset == 0x4000 and _r_info == 0x17:      # __dso_handle 自指
        struct.pack_into('<I', data, _o, GAIN_SLOT)
        _relocated = True
        break
assert _relocated, 'no R_ARM_RELATIVE for __dso_handle'
print('gain fn: +0x383c8 -> 0x%x (reloc r_offset 0x4000 -> 0x%x)' %
      (GAIN_FN, GAIN_SLOT))

# ---------- 17. 让 "档位=-1" 那次查表不再除零 ----------
# 0x28728 起的 cmd 0x12 处理器（calculate_exposure_start_timestamp）会做
#     divisor = *(u32*)(sensor_lib + 0x37c00 + 0x25c + 48*res_idx + 0xC)
#     result  = frame_lines * 1e9 / divisor
# res_idx 存在 sensor_lib_params+0x66（int16），停止/反初始化时被 0x23796 的
# `movw r0,#0xffff` 写成 -1（"未选定"）。此时 SOF 驱动的 sensor_fc_process
# 还会再跑一帧，表项落到表前全零填充区，divisor=0 → __aeabi_ldivmod 除零
# → daemon SIGFPE（实测：按停止键必然复现，录好的 .tmp 一起丢）。
# 修法：在那片填充区里填一个非零像素时钟。表前 4 字节才是 "num res"，
# E(-1)+0xC 位于纯 0 填充区，不影响任何真实表项，也不改 -1 的语义。
RES_TBL_COUNT_OFF = 0x385D0 - 4       # 表基-4 = 档位数（应为 5）
RES_TBL = RES_TBL_COUNT_OFF + 4
def off2va(off):
    for v, o, s in L:
        if o <= off < o + s:
            return v + (off - o)
    raise ValueError('bad off 0x%x' % off)
_n_res, = struct.unpack_from('<I', data, RES_TBL_COUNT_OFF)
assert _n_res == 5, 'res table count %d != 5' % _n_res
_PCLK_OFF = RES_TBL - 48 + 0xC        # E(-1)+0xC = 表基-36
assert _PCLK_OFF == 0x385AC, hex(_PCLK_OFF)
_cur, = struct.unpack_from('<I', data, _PCLK_OFF)
assert _cur == 0, 'E(-1)+0xC not in zero padding (0x%x)' % _cur
_good_pclk, = struct.unpack_from('<I', data, RES_TBL + 0xC)   # 抄第 0 档
assert _good_pclk, 'entry0 pclk is zero'
w32(off2va(_PCLK_OFF), _good_pclk)
print('res_idx=-1 pclk seed: file 0x%x (va 0x%x) = %d' %
      (_PCLK_OFF, off2va(_PCLK_OFF), _good_pclk))

open(DST, 'wb').write(bytes(data))
print('written', DST)
