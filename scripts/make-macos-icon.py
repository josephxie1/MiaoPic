#!/usr/bin/env python3
"""make-macos-icon.py — 由压平的方形图标生成 macOS 分层图标，并编译成 App 用的资源。

用法（三个参数都必填）：
    python3 scripts/make-macos-icon.py \\
        --source assets/icons/miao.png \\
        --icon assets/icons/MiaoPic.icon \\
        --compiled apps/desktop-qt/resources/macos

依赖：Pillow、numpy；编译一步需要完整的 Xcode 26 及以上（actool），只装 Command Line Tools 不够。
xcode-select 指向 Command Line Tools 时，在命令前加
    DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer

为什么要分层：
    macOS 26 起，系统会把所有 App 图标套进统一的圆角外形并加上玻璃边，一整张压平的图
    在 Dock 里是「贴」在底板上的，没有层次。系统原生的做法是 Icon Composer 的 .icon 文档：
    底板填充 + 若干带透明通道的图层，由系统实时渲染高光、投影和深色外观。

本脚本做三件事：
    1. 抠图：把原画里的主体（两半照片 + 猫爪 + 故障条）从深紫背景中分离出来；
    2. 分层：再把猫爪单独拆成上层，让它悬在照片上方投下影子；
    3. 写出 .icon 文档，并用 actool 编译出 Assets.car（分层图标本体）
       和 <名字>.icns（不认分层图标的旧系统使用）。
原画的图形本身不改动；抠图阈值和猫爪范围是按 assets/icons/miao.png 调的，换图要重调。
"""
import argparse
import json
import pathlib
import shutil
import subprocess
import sys
import tempfile

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

# Icon Composer 的画布：1024×1024，整张画布就是图标底板（外形、留白和外投影由系统负责）。
CANVAS = 1024
# 与 CMakeLists.txt 的 CMAKE_OSX_DEPLOYMENT_TARGET 保持一致。
MIN_MACOS = "12.0"

# ---- 抠图参数（针对 miao.png）----
BACKGROUND_MAX_LUMA = 0.17      # 亮度低于它的像素确定是背景，用来估计背景色场
BACKGROUND_FIELD_SIGMA = 28     # 背景色场的平滑半径（源图像素）
MATTE_DISTANCE = (0.07, 0.17)   # 与背景色场的色差：小于下限全透明，大于上限不透明
PLATE_LIKE_LUMA = (0.20, 0.29)  # 亮度落在下限以下的暗紫像素视同底板，透明掉

# ---- 猫爪范围（按 729px 源图坐标圈的多边形，运行时换算到画布）----
PAW_REGION_729 = [(455, 0), (729, 0), (729, 150), (640, 215), (575, 300), (545, 372), (500, 392),
                  (330, 392), (300, 330), (318, 235), (390, 150), (440, 60)]
PAW_MIN_WARMTH = 0.035          # R-B 大于它算暖色（奶白 / 橘 / 藕粉）；照片白边和天空偏冷

# ---- 底板与图层效果 ----
PLATE_LIGHT = ("#45297f", "#1a1038")   # 浅色外观：上 → 下
PLATE_DARK = ("#22143f", "#0c0719")    # 深色外观：保留品牌紫，不让系统换成纯黑
SHADOW_OPACITY = 1.0


def fail(message):
    sys.stderr.write(message + "\n")
    sys.exit(1)


def smoothstep(value, low, high):
    t = np.clip((value - low) / (high - low), 0, 1)
    return t * t * (3 - 2 * t)


def gaussian(array, sigma):
    image = Image.fromarray(np.clip(array * 255, 0, 255).astype(np.uint8))
    return np.asarray(image.filter(ImageFilter.GaussianBlur(sigma))).astype(np.float32) / 255.0


def extract_foreground(source_path):
    """返回画布尺寸的 RGBA（float，0–1，非预乘）：主体不透明，背景透明。"""
    source = Image.open(source_path).convert("RGBA")
    if source.width != source.height:
        fail("源图必须是正方形，实际是 %d×%d" % source.size)
    pixels = np.asarray(source).astype(np.float32) / 255.0
    rgb, source_alpha = pixels[..., :3], pixels[..., 3]
    luma = (rgb * np.array([0.2126, 0.7152, 0.0722], dtype=np.float32)).sum(-1)

    # 背景色场：只拿「肯定是背景」的像素做归一化卷积，补全出一张平滑的背景色图。
    sure_background = ((luma < BACKGROUND_MAX_LUMA) & (source_alpha > 0.99)).astype(np.float32)
    weight = np.maximum(gaussian(sure_background, BACKGROUND_FIELD_SIGMA), 1e-3)
    field = np.stack(
        [gaussian(rgb[..., c] * sure_background, BACKGROUND_FIELD_SIGMA) / weight for c in range(3)], -1)

    # 与背景色场的色差越大越不透明。
    alpha = smoothstep(np.sqrt(((rgb - field) ** 2).sum(-1)), *MATTE_DISTANCE)

    # 清掉和底板几乎同色的暗紫像素（撕裂缝里的残渣、暗色故障条）：
    # 透明后由底板本身的暗紫补上，观感不变；留着会被系统勾上一圈玻璃高光，显脏。
    alpha = alpha * smoothstep(luma, *PLATE_LIKE_LUMA)

    # 先侵蚀再还原，抹掉孤立碎点，不动成块的图形。
    mask = Image.fromarray((alpha * 255).astype(np.uint8))
    opened = mask.filter(ImageFilter.MinFilter(3)).filter(ImageFilter.MaxFilter(5))
    alpha = np.minimum(alpha, np.asarray(opened).astype(np.float32) / 255.0)

    # 半透明边缘像素里混着背景的暗紫，按合成公式反解出纯前景色。
    foreground = np.clip((rgb - (1 - alpha[..., None]) * field) / np.maximum(alpha, 0.05)[..., None], 0, 1)
    alpha = alpha * source_alpha

    # 预乘后再缩放到画布尺寸，边缘不出黑边。
    premultiplied = np.dstack([foreground * alpha[..., None], alpha])
    scaled = Image.fromarray((premultiplied * 255).round().astype(np.uint8), "RGBa")
    scaled = scaled.resize((CANVAS, CANVAS), Image.LANCZOS).convert("RGBA")
    return np.asarray(scaled).astype(np.float32) / 255.0


def largest_component(mask):
    """4 邻域里面积最大的连通块。"""
    height, width = mask.shape
    labels = np.zeros(mask.shape, np.int32)
    best_label, best_size, current = 0, 0, 0
    for start_y, start_x in zip(*np.nonzero(mask)):
        if labels[start_y, start_x]:
            continue
        current += 1
        labels[start_y, start_x] = current
        stack, size = [(start_y, start_x)], 0
        while stack:
            y, x = stack.pop()
            size += 1
            for ny, nx in ((y + 1, x), (y - 1, x), (y, x + 1), (y, x - 1)):
                if 0 <= ny < height and 0 <= nx < width and mask[ny, nx] and not labels[ny, nx]:
                    labels[ny, nx] = current
                    stack.append((ny, nx))
        if size > best_size:
            best_label, best_size = current, size
    if best_label == 0:
        fail("没有找到猫爪：检查 PAW_REGION_729 和 PAW_MIN_WARMTH 是否还适用于这张源图")
    return labels == best_label


def extract_paw(foreground):
    """从主体里分出猫爪：暖色 + 圈定范围 + 最大连通块。返回同尺寸 RGBA。"""
    rgb, alpha = foreground[..., :3], foreground[..., 3]
    region = Image.new("L", (CANVAS, CANVAS), 0)
    ImageDraw.Draw(region).polygon([(x * CANVAS / 729, y * CANVAS / 729) for x, y in PAW_REGION_729], fill=255)
    inside = np.asarray(region) > 0
    seed = ((rgb[..., 0] - rgb[..., 2]) > PAW_MIN_WARMTH) & (alpha > 0.5) & inside

    # 闭运算填上爪缝描边、故障色条造成的小洞；再开运算去掉零散的暖色碎点。
    mask = Image.fromarray((seed * 255).astype(np.uint8))
    close = max(3, int(round(CANVAS / 729 * 9)) | 1)
    mask = mask.filter(ImageFilter.MaxFilter(close)).filter(ImageFilter.MinFilter(close))
    mask = mask.filter(ImageFilter.MinFilter(5)).filter(ImageFilter.MaxFilter(5))
    paw = largest_component((np.asarray(mask) > 127) & inside).astype(np.float32)

    # 边缘略微羽化，且不超出主体自身的透明度。
    soft = np.asarray(Image.fromarray((paw * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(0.8)))
    return np.dstack([rgb, np.minimum(soft.astype(np.float32) / 255.0, alpha)])


def save_layer(layer, path):
    Image.fromarray((layer * 255).round().astype(np.uint8), "RGBA").save(path)


def color(hex_value):
    value = hex_value.lstrip("#")
    red, green, blue = (int(value[i:i + 2], 16) / 255 for i in (0, 2, 4))
    return "extended-srgb:%.5f,%.5f,%.5f,1.00000" % (red, green, blue)


def write_icon_document(icon_dir, foreground, paw):
    if icon_dir.exists():
        shutil.rmtree(icon_dir)
    (icon_dir / "Assets").mkdir(parents=True)
    save_layer(foreground, icon_dir / "Assets" / "photos.png")
    save_layer(paw, icon_dir / "Assets" / "paw.png")

    def group(image_name, name):
        return {
            "layers": [{"glass": True, "image-name": image_name, "name": name}],
            "shadow": {"kind": "neutral", "opacity": SHADOW_OPACITY},
            "specular": True,
            "translucency": {"enabled": False, "value": 0.5},
        }

    document = {
        "fill-specializations": [
            {"value": {"linear-gradient": [color(PLATE_LIGHT[0]), color(PLATE_LIGHT[1])]}},
            {"appearance": "dark", "value": {"linear-gradient": [color(PLATE_DARK[0]), color(PLATE_DARK[1])]}},
        ],
        # 排在前面的组在上层：猫爪压在照片上。下层保留完整主体（含猫爪像素），两层之间不会露缝。
        "groups": [group("paw.png", "paw"), group("photos.png", "photos")],
        "supported-platforms": {"squares": ["macOS"]},
    }
    (icon_dir / "icon.json").write_text(json.dumps(document, indent=2, ensure_ascii=False) + "\n")


def compile_icon(icon_dir, compiled_dir):
    if subprocess.run(["xcrun", "--find", "actool"], capture_output=True).returncode != 0:
        fail("找不到 actool：编译分层图标需要完整的 Xcode。\n"
             "xcode-select 指向 Command Line Tools 时，在命令前加 "
             "DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer 再运行。")
    compiled_dir.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as scratch:
        # actool 输出的 Info.plist 片段只有 CFBundleIconFile / CFBundleIconName 两个键，
        # 已经写在 apps/desktop-qt/resources/macos/Info.plist.in 里，这里不留。
        result = subprocess.run(
            ["xcrun", "actool", str(icon_dir),
             "--compile", str(compiled_dir),
             "--app-icon", icon_dir.stem,
             "--platform", "macosx",
             "--minimum-deployment-target", MIN_MACOS,
             "--output-partial-info-plist", str(pathlib.Path(scratch) / "partial.plist"),
             "--output-format", "human-readable-text",
             "--errors", "--warnings"],
            capture_output=True, text=True)
    if result.returncode != 0:
        fail("actool 失败（退出码 %d）:\n%s%s" % (result.returncode, result.stdout, result.stderr))
    for name in ("Assets.car", icon_dir.stem + ".icns"):
        if not (compiled_dir / name).is_file():
            fail("actool 没有产出 %s:\n%s%s" % (name, result.stdout, result.stderr))


def main():
    parser = argparse.ArgumentParser(description="生成并编译 macOS 分层应用图标")
    parser.add_argument("--source", required=True, type=pathlib.Path, help="压平的方形源图（PNG）")
    parser.add_argument("--icon", required=True, type=pathlib.Path, help="输出的 Icon Composer 文档目录（.icon）")
    parser.add_argument("--compiled", required=True, type=pathlib.Path, help="Assets.car 与 .icns 的输出目录")
    arguments = parser.parse_args()
    if arguments.icon.suffix != ".icon":
        fail("--icon 必须以 .icon 结尾，实际是 %s" % arguments.icon)

    foreground = extract_foreground(arguments.source)
    paw = extract_paw(foreground)
    write_icon_document(arguments.icon, foreground, paw)
    compile_icon(arguments.icon, arguments.compiled)
    print("分层图标: %s" % arguments.icon)
    print("编译产物: %s/Assets.car, %s/%s.icns" % (arguments.compiled, arguments.compiled, arguments.icon.stem))


if __name__ == "__main__":
    main()
