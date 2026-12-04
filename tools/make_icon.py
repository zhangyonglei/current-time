#!/usr/bin/env python3
"""生成 CurrentTime 图标：黑底霓虹表盘，输出 assets/icon.icns 与各尺寸预览。

依赖：Pillow。运行：python3 tools/make_icon.py
"""
import math
import os
import shutil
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

    subprocess.run(["iconutil", "-c", "icns", ICONSET, "-o", ICNS], check=True)
    print("icon:", ICNS, os.path.getsize(ICNS), "bytes")


if __name__ == "__main__":
    export(build_master())
