"""生成 c4efIcon.bam —— 侵蚀度的 5 档头像图标（BAM V1，5 帧 32×32）。

为什么只有 5 档：statdesc.2da 是所有 mod 共享的表，`142` 的 id 又按**行号**取图，
一家占 29 行会把后面的 mod 挤到没位子。精确数值改由消息栏播报（见 M_C4EF.lua 的
SayErosion），图标只表示「现在有多严重」。

图形：5 条横杠的计量表，亮起 t 条 = 第 t 档，颜色随档位黄→橙→红→深红→紫红；
没亮的杠用暗灰色留在原位，这样玩家能看出总档数。

文件布局照 IESDP 的 BAM V1（与之前的 c4efIcon.bam 完全一致）：
  0x00 头 24 字节（frames/cycles/CI + 帧表/调色板/LUT 三个偏移）
  帧表 5×12 → cycle 条目 4 → 调色板 1024 → LUT 5×2 → 帧数据
调色板是 BB GG RR AA；没有 RGB(0,255,0) 时引擎把索引 0 当透明色，
所以本文件把透明像素写成 0，调色板第 0 项留空。

用法： python tools/make_c4ef_icon.py [输出路径]
"""

import struct
import sys

W = H = 32
TIERS = 5

# 档位色（R, G, B）；BAM 调色板按 BB GG RR AA 存
TIER_RGB = [
    (222, 196, 70),   # 1 轻微
    (226, 148, 36),   # 2 轻度
    (214, 78, 30),    # 3 中度
    (184, 26, 34),    # 4 严重
    (128, 12, 56),    # 5 极重
]
EMPTY_RGB = (72, 60, 60)   # 没亮起的杠

BAR_X = 6
BAR_W = 20
BAR_H = 4
BAR_GAP = 2


def bar_rows(i):
    """第 i 条杠（1 = 最下面）占的 y 范围。"""
    y2 = 29 - (i - 1) * (BAR_H + BAR_GAP)
    return y2 - BAR_H + 1, y2


def make_frame(tier):
    px = [0] * (W * H)
    for i in range(1, TIERS + 1):
        color = tier if i <= tier else 0xFF   # 0xFF = 占位，下面换成 EMPTY
        y1, y2 = bar_rows(i)
        for y in range(y1, y2 + 1):
            for x in range(BAR_X, BAR_X + BAR_W):
                px[y * W + x] = color
    return px


def rle(px):
    out = bytearray()
    i = 0
    n = len(px)
    while i < n:
        v = px[i]
        if v == 0:
            j = i
            while j < n and px[j] == 0:
                j += 1
            run = j - i
            while run > 0:
                take = min(run, 256)
                out.append(0)
                out.append(take - 1)
                run -= take
            i = j
        else:
            out.append(v)
            i += 1
    return bytes(out)


def palette():
    pal = bytearray(1024)
    def put(idx, rgb):
        r, g, b = rgb
        pal[idx * 4:idx * 4 + 4] = bytes((b, g, r, 255))
    for i, rgb in enumerate(TIER_RGB, start=1):
        put(i, rgb)
    put(6, EMPTY_RGB)
    return bytes(pal)


def build():
    # 0xFF 占位换成 EMPTY（第 6 号索引）
    frames = []
    for t in range(1, TIERS + 1):
        px = [6 if v == 0xFF else v for v in make_frame(t)]
        frames.append(rle(px))

    entries_off = 24
    cycles_off = entries_off + 12 * TIERS
    palette_off = cycles_off + 4
    lut_off = palette_off + 1024
    data_off = lut_off + 2 * TIERS

    head = b'BAM ' + b'V1  '
    head += struct.pack('<H', TIERS)   # 帧数
    head += struct.pack('<B', 1)       # cycle 数
    head += struct.pack('<B', 0)       # RLE 压缩色索引（0 = 透明色）
    head += struct.pack('<III', entries_off, palette_off, lut_off)

    body = bytearray()
    off = data_off
    for data in frames:
        body += struct.pack('<HHhhI', W, H, W // 2, H // 2, off)
        off += len(data)
    body += struct.pack('<HH', TIERS, 0)          # 一个 cycle：5 帧，从 LUT[0] 开始
    body += palette()
    body += struct.pack('<%dH' % TIERS, *range(TIERS))
    for data in frames:
        body += data

    return head + bytes(body)


if __name__ == '__main__':
    out = sys.argv[1] if len(sys.argv) > 1 else 'c4EternalForce/bam/c4efIcon.bam'
    data = build()
    with open(out, 'wb') as f:
        f.write(data)
    print('%s: %d bytes, %d frames' % (out, len(data), TIERS))
