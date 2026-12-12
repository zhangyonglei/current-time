#!/usr/bin/env python3
"""生成 CurrentTime 图标：黑底霓虹表盘，输出 assets/icon.icns 与各尺寸预览。

依赖：Pillow。运行：python3 tools/make_icon.py
"""
import hashlib
import math
import os
import shutil
import struct
import subprocess

from PIL import Image, ImageChops, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSETS = os.path.join(ROOT, "assets")
BUILD = os.path.join(ROOT, "build")
MASTER = os.path.join(BUILD, "icon-master.png")
ICONSET = os.path.join(BUILD, "CurrentTime.iconset")
ICNS = os.path.join(ASSETS, "CurrentTime.icns")

# 1024 设计坐标 -> 2x 超采样画布，保证线条抗锯齿
OUT = 1024
SS = 2048
K = SS / OUT

BLACK = (0, 0, 0)
LIME = (198, 255, 66)
AMBER = (255, 182, 40)
CX = CY = 512.0


def px(v):
    return int(round(v * K))


def point(radius, degrees):
    """表盘角度：0° 在 12 点方向，顺时针为正。"""
    rad = math.radians(degrees)
    return CX + radius * math.sin(rad), CY - radius * math.cos(rad)


def draw_cap(draw, xy, width, color):
    r = px(width) / 2.0
    x, y = px(xy[0]), px(xy[1])
    draw.ellipse([x - r, y - r, x + r, y + r], fill=color)


def draw_line(draw, p1, p2, color, width):
    draw.line([px(p1[0]), px(p1[1]), px(p2[0]), px(p2[1])], fill=color, width=px(width))
    draw_cap(draw, p1, width, color)
    draw_cap(draw, p2, width, color)


def build_master():
    canvas = Image.new("RGBA", (SS, SS), BLACK + (255,))
    neon = Image.new("RGBA", (SS, SS), (0, 0, 0, 0))
    draw = ImageDraw.Draw(neon)

    # 外圈刻度环
    ring_r, ring_w = 272, 3
    draw.ellipse(
        [px(CX - ring_r), px(CY - ring_r), px(CX + ring_r), px(CY + ring_r)],
        outline=LIME + (190,),
        width=px(ring_w),
    )

    # 12 个刻度
    for i in range(12):
        angle = i * 30
        major = i % 3 == 0
        inner = 224 if major else 238
        outer = 258 if major else 252
        color = AMBER + (235,) if major else LIME + (205,)
        draw_line(draw, point(inner, angle), point(outer, angle), color, 5 if major else 3)

    # 经线 / 纬线：暗示「世界时区」
    globe = LIME + (42,)
    draw.ellipse([px(CX - 150), px(CY - 180), px(CX + 150), px(CY + 180)],
                 outline=globe, width=px(2))
    draw.ellipse([px(CX - 62), px(CY - 180), px(CX + 62), px(CY + 180)],
                 outline=globe, width=px(2))
    draw.ellipse([px(CX - 150), px(CY - 70), px(CX + 150), px(CY + 70)],
                 outline=globe, width=px(2))

    # 10:10 指针
    draw_line(draw, (CX, CY), point(118, 305), LIME + (255,), 13)
    draw_line(draw, (CX, CY), point(178, 60), LIME + (255,), 9)

    # 琥珀秒针与针尖光点
    draw_line(draw, point(-34, 120), point(206, 120), AMBER + (255,), 3)
    draw_cap(draw, point(206, 120), 13, AMBER + (255,))

    # 中心轴：黑底挖空 + 荧光环 + 琥珀核心
    draw.ellipse([px(CX - 17), px(CY - 17), px(CX + 17), px(CY + 17)], fill=BLACK + (255,))
    draw.ellipse([px(CX - 12), px(CY - 12), px(CX + 12), px(CY + 12)],
                 outline=LIME + (255,), width=px(4))
    draw.ellipse([px(CX - 5), px(CY - 5), px(CX + 5), px(CY + 5)], fill=AMBER + (255,))

    # 顶部进度弧（12 点 -> 4 点）
    arc_r, arc_w = 296, 7
    bbox = [px(CX - arc_r), px(CY - arc_r), px(CX + arc_r), px(CY + arc_r)]
    draw.arc(bbox, start=270, end=30, fill=AMBER + (225,), width=px(arc_w))
    draw_cap(draw, point(arc_r, 0), arc_w, AMBER + (225,))
    draw_cap(draw, point(arc_r, 120), arc_w, AMBER + (225,))

    # 霓虹辉光：模糊后叠加到底图
    glow = Image.alpha_composite(Image.new("RGBA", (SS, SS), BLACK + (255,)), neon).convert("RGB")
    glow = glow.filter(ImageFilter.GaussianBlur(px(11)))
    glow = glow.point(lambda v: min(255, int(v * 0.95)))
    canvas = ImageChops.add(canvas.convert("RGB"), glow).convert("RGBA")

    # 清晰线条层
    sharp = neon.resize((OUT, OUT), Image.LANCZOS)
    canvas = canvas.resize((OUT, OUT), Image.LANCZOS)
    canvas = Image.alpha_composite(canvas, sharp)

    # 细边框
    border = Image.new("RGBA", (SS, SS), (0, 0, 0, 0))
    bdraw = ImageDraw.Draw(border)
    bdraw.rounded_rectangle(
        [px(100) + px(1), px(100) + px(1), px(924) - px(1), px(924) - px(1)],
        radius=px(185),
        outline=LIME + (58,),
        width=px(2),
    )
    canvas = Image.alpha_composite(canvas, border.resize((OUT, OUT), Image.LANCZOS))

    # macOS 圆角方形遮罩（824x824，圆角 185）
    mask = Image.new("L", (SS, SS), 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        [px(100), px(100), px(924), px(924)], radius=px(185), fill=255
    )
    mask = mask.resize((OUT, OUT), Image.LANCZOS)
    canvas.putalpha(mask)
    return canvas


def find_pngcrush():
    """Xcode 自带的 pngcrush；找不到时返回 None。"""
    try:
        result = subprocess.run(["xcrun", "--find", "pngcrush"],
                                capture_output=True, text=True, check=True)
        path = result.stdout.strip()
        if path:
            return path
    except (OSError, subprocess.CalledProcessError):
        pass
    return shutil.which("pngcrush")


def crush_pngs(directory, pngcrush):
    """逐个 PNG 无损重压；pngcrush 不可用时保留原图。"""
    if pngcrush is None:
        return
    for name in sorted(os.listdir(directory)):
        if not name.endswith(".png"):
            continue
        src = os.path.join(directory, name)
        tmp = src + ".crushed"
        try:
            subprocess.run([pngcrush, "-q", "-brute", src, tmp],
                           check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            os.replace(tmp, src)
        except (OSError, subprocess.CalledProcessError):
            if os.path.exists(tmp):
                os.remove(tmp)


def shrink_icns_pngs(path, iconset):
    """用 iconset 里的同尺寸 PNG 替换 icns 中被 iconutil 重新编码变大的 PNG 块。"""
    with open(path, "rb") as f:
        data = f.read()
    signature = b"\x89PNG\r\n\x1a\n"

    by_size = {}
    for name in os.listdir(iconset):
        if not name.endswith(".png"):
            continue
        file_path = os.path.join(iconset, name)
        with Image.open(file_path) as image:
            with open(file_path, "rb") as f:
                by_size[image.size] = f.read()

    chunks = []
    offset = 8
    while offset + 8 <= len(data):
        chunk_type = data[offset:offset + 4]
        length = struct.unpack(">I", data[offset + 4:offset + 8])[0]
        if length < 8 or offset + length > len(data):
            break
        payload = data[offset + 8:offset + length]
        if payload[:8] == signature:
            width, height = struct.unpack(">II", payload[16:24])
            payload = by_size.get((width, height), payload)
        chunks.append((chunk_type, payload))
        offset += length

    out = bytearray(b"icns\x00\x00\x00\x00")
    for chunk_type, payload in chunks:
        out += chunk_type + struct.pack(">I", len(payload) + 8) + payload
    out[4:8] = struct.pack(">I", len(out))
    with open(path, "wb") as f:
        f.write(out)


def drop_duplicate_icns_chunks(path):
    """icns 的 128@2x/256@2x（ic13/ic14）与对应 1x 块像素完全相同，去掉重复块可省约 29KB。"""
    with open(path, "rb") as f:
        data = f.read()

    chunks = []
    offset = 8
    while offset + 8 <= len(data):
        chunk_type = data[offset:offset + 4]
        length = struct.unpack(">I", data[offset + 4:offset + 8])[0]
        if length < 8 or offset + length > len(data):
            break
        chunks.append((chunk_type, data[offset + 8:offset + length]))
        offset += length

    one_x_hashes = {hashlib.md5(payload).hexdigest()
                    for chunk_type, payload in chunks if chunk_type in (b"ic08", b"ic09")}
    body = bytearray()
    for chunk_type, payload in chunks:
        if chunk_type in (b"ic13", b"ic14"):
            if hashlib.md5(payload).hexdigest() in one_x_hashes:
                continue
        body += chunk_type + struct.pack(">I", len(payload) + 8) + payload

    out = bytearray(b"icns\x00\x00\x00\x00") + body
    out[4:8] = struct.pack(">I", len(out))
    with open(path, "wb") as f:
        f.write(out)


def export(canvas):
    os.makedirs(ASSETS, exist_ok=True)
    os.makedirs(BUILD, exist_ok=True)
    if os.path.isdir(ICONSET):
        shutil.rmtree(ICONSET)
    os.makedirs(ICONSET)

    canvas.save(MASTER, "PNG", optimize=True)

    sizes = {
        "icon_16x16.png": 16,
        "icon_16x16@2x.png": 32,
        "icon_32x32.png": 32,
        "icon_32x32@2x.png": 64,
        "icon_128x128.png": 128,
        "icon_128x128@2x.png": 256,
        "icon_256x256.png": 256,
        "icon_256x256@2x.png": 512,
        "icon_512x512.png": 512,
        "icon_512x512@2x.png": 1024,
    }
    for name, size in sizes.items():
        image = canvas.resize((size, size), Image.LANCZOS)
        if size >= 128:
            # 大尺寸量化为 256 色：视觉几乎无损，PNG 体积降到约 1/3
            alpha = image.getchannel("A")
            image = image.convert("RGB").quantize(
                colors=256, method=Image.FASTOCTREE, dither=Image.Dither.NONE
            ).convert("RGBA")
            image.putalpha(alpha)
        image.save(os.path.join(ICONSET, name), "PNG", optimize=True)

    crush_pngs(ICONSET, find_pngcrush())
    subprocess.run(["iconutil", "-c", "icns", ICONSET, "-o", ICNS], check=True)
    shrink_icns_pngs(ICNS, ICONSET)
    drop_duplicate_icns_chunks(ICNS)
    print("icon:", ICNS, os.path.getsize(ICNS), "bytes")


if __name__ == "__main__":
    export(build_master())
