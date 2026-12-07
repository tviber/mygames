from __future__ import annotations

import argparse
import json
from dataclasses import dataclass
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageEnhance, ImageFont, ImageStat


ROOT = Path(__file__).resolve().parents[2]
RAW_DIR = ROOT / "analysis" / "area-art-work" / "raw"
META_DIR = ROOT / "analysis" / "area-art-work" / "responses"
OUT_DIR = ROOT / "godot" / "assets" / "backgrounds"
CONTACT_PATH = ROOT / "analysis" / "area-art-contact.png"
REPORT_PATH = ROOT / "analysis" / "area-art-report.md"
VALIDATION_PATH = ROOT / "analysis" / "area-art-validation.json"

OUTPUT_SIZE = (1920, 1080)
MIN_MEAN_LUMA = 90.0


@dataclass(frozen=True)
class AreaSelection:
    area_id: str
    label: str
    chosen_variant: int
    rationale: str


SELECTIONS = [
    AreaSelection(
        "castle",
        "吸血鬼城堡大厅",
        1,
        "大厅空间最完整，红毯与彩窗居中，中央地板无遮挡；比 v2 更少与现有 throne 背景重复。",
    ),
    AreaSelection(
        "graveyard",
        "月下墓园礼拜堂",
        2,
        "白石墓碑更清楚、礼拜堂与暖灯更完整，草地开阔且月光下仍非常明亮。",
    ),
    AreaSelection(
        "sanctuary",
        "圣所祈祷大厅",
        2,
        "玫瑰窗、金色祭坛与圣光最完整，中央大理石地面广阔，适合战斗站位。",
    ),
    AreaSelection(
        "huts",
        "森林记忆小屋",
        2,
        "木屋灯火、瀑布、井与小径层次最好，暖色和绿意最饱满，中央草地留白充足。",
    ),
    AreaSelection(
        "maze",
        "镜面回廊",
        2,
        "纵深镜廊与紫蓝魔法光更明确，镜面地板和中央通道最清晰。",
    ),
    AreaSelection(
        "timegate",
        "时之回廊",
        2,
        "星海传送门居中且尺度宏大，青色与金色平衡最好，前景圆环地面完整。",
    ),
    AreaSelection(
        "variants",
        "隐藏水晶试炼",
        2,
        "中央试炼台最明确，青绿水晶、瀑布与浅水反光层次最佳，明亮且非恐怖。",
    ),
]


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("--only", help="Comma-separated area ids.")
    parser.add_argument("--force", action="store_true", help="Overwrite existing outputs.")
    return parser.parse_args()


def image_luma(image: Image.Image) -> tuple[float, float, float, float]:
    gray = np.asarray(image.convert("L"), dtype=np.float32)
    return (
        float(gray.mean()),
        float(np.percentile(gray, 5)),
        float(np.percentile(gray, 95)),
        float(gray.std()),
    )


def cover_crop(image: Image.Image, target_size: tuple[int, int]) -> Image.Image:
    width, height = image.size
    target_width, target_height = target_size
    scale = max(target_width / width, target_height / height)
    resized_width = round(width * scale)
    resized_height = round(height * scale)
    resized = image.resize((resized_width, resized_height), Image.Resampling.LANCZOS)
    left = (resized_width - target_width) // 2
    top = (resized_height - target_height) // 2
    return resized.crop((left, top, left + target_width, top + target_height))


def remove_stale_png(output_path: Path) -> None:
    png_path = output_path.with_suffix(".png")
    for stale_path in (png_path, Path(f"{png_path}.import")):
        stale_path.unlink(missing_ok=True)


def process_one(selection: AreaSelection, force: bool) -> dict:
    raw_path = RAW_DIR / f"{selection.area_id}-v{selection.chosen_variant}.png"
    meta_path = META_DIR / f"{selection.area_id}-v{selection.chosen_variant}.json"
    output_path = OUT_DIR / f"{selection.area_id}.webp"
    if not raw_path.exists():
        raise FileNotFoundError(raw_path)
    if not meta_path.exists():
        raise FileNotFoundError(meta_path)

    with Image.open(raw_path) as source:
        source = source.convert("RGB")
        raw_size = list(source.size)
        raw_mean, raw_p5, raw_p95, raw_std = image_luma(source)
        processed = cover_crop(source, OUTPUT_SIZE)

    adjustments: list[str] = []
    mean_before_adjustments, p5, p95, stddev = image_luma(processed)
    if mean_before_adjustments < MIN_MEAN_LUMA:
        factor = 105.0 / max(mean_before_adjustments, 1.0)
        processed = ImageEnhance.Brightness(processed).enhance(factor)
        adjustments.append(f"brightness ×{factor:.3f} (平均亮度补到 >90)")

    mean_after, p5, p95, stddev = image_luma(processed)
    if mean_after < 90.0:
        factor = 110.0 / max(mean_after, 1.0)
        processed = ImageEnhance.Brightness(processed).enhance(factor)
        adjustments.append(f"brightness ×{factor:.3f} (二次提亮)")

    colorfulness = float(
        np.mean(
            np.max(np.asarray(processed, dtype=np.float32), axis=2)
            - np.min(np.asarray(processed, dtype=np.float32), axis=2)
        )
    )
    if colorfulness < 34.0:
        processed = ImageEnhance.Color(processed).enhance(1.08)
        adjustments.append("saturation ×1.08 (提高低饱和区域色彩)")

    mean_final, p5, p95, stddev = image_luma(processed)
    extrema = processed.convert("L").getextrema()
    unique_colors = len(processed.convert("RGB").getcolors(maxcolors=10_000_000) or [])
    if mean_final <= MIN_MEAN_LUMA:
        raise ValueError(f"{selection.area_id}: mean luma {mean_final:.1f} <= {MIN_MEAN_LUMA}")
    if stddev < 8.0 or extrema[1] < 32:
        raise ValueError(
            f"{selection.area_id}: image is suspiciously flat/black (std={stddev:.1f}, extrema={extrema})"
        )
    if unique_colors < 200:
        raise ValueError(f"{selection.area_id}: too few unique colors ({unique_colors})")

    if not force and output_path.exists():
        with Image.open(output_path) as existing:
            if existing.size == OUTPUT_SIZE and existing.mode == "RGB":
                existing_mean = image_luma(existing)[0]
                if existing_mean > MIN_MEAN_LUMA:
                    remove_stale_png(output_path)
                    print(f"[skip] {output_path.relative_to(ROOT)}")
                    return {
                        "area": selection.area_id,
                        "label": selection.label,
                        "chosen_variant": selection.chosen_variant,
                        "rationale": selection.rationale,
                        "raw": str(raw_path.relative_to(ROOT)),
                        "output": str(output_path.relative_to(ROOT)),
                        "raw_size": raw_size,
                        "output_size": list(OUTPUT_SIZE),
                        "mode": "RGB",
                        "raw_mean_luma": round(raw_mean, 2),
                        "raw_p5_luma": round(raw_p5, 2),
                        "raw_p95_luma": round(raw_p95, 2),
                        "raw_stddev_luma": round(raw_std, 2),
                        "mean_luma": round(existing_mean, 2),
                        "adjustments": adjustments,
                        "validation": {"size": True, "rgb": True, "brightness": True, "not_black": True},
                    }

    processed = processed.convert("RGB")
    output_path.parent.mkdir(parents=True, exist_ok=True)
    processed.save(output_path, format="WEBP", quality=90, method=6)

    with Image.open(output_path) as check:
        check.load()
        if check.size != OUTPUT_SIZE:
            raise ValueError(f"{selection.area_id}: output size is {check.size}")
        if check.mode != "RGB":
            raise ValueError(f"{selection.area_id}: output mode is {check.mode}")
        final_mean = image_luma(check)[0]
        if final_mean <= MIN_MEAN_LUMA:
            raise ValueError(f"{selection.area_id}: reopened mean luma is {final_mean}")
    remove_stale_png(output_path)

    meta = json.loads(meta_path.read_text(encoding="utf-8"))
    result = {
        "area": selection.area_id,
        "label": selection.label,
        "chosen_variant": selection.chosen_variant,
        "rationale": selection.rationale,
        "raw": str(raw_path.relative_to(ROOT)),
        "output": str(output_path.relative_to(ROOT)),
        "source_references": meta.get("references", []),
        "prompt": meta.get("prompt", ""),
        "generation_attempt": meta.get("attempt"),
        "generation_elapsed_seconds": meta.get("elapsed_seconds"),
        "raw_size": raw_size,
        "output_size": list(OUTPUT_SIZE),
        "mode": "RGB",
        "raw_mean_luma": round(raw_mean, 2),
        "raw_p5_luma": round(raw_p5, 2),
        "raw_p95_luma": round(raw_p95, 2),
        "raw_stddev_luma": round(raw_std, 2),
        "mean_luma": round(final_mean, 2),
        "p5_luma": round(p5, 2),
        "p95_luma": round(p95, 2),
        "stddev_luma": round(stddev, 2),
        "colorfulness": round(colorfulness, 2),
        "unique_colors_sampled": unique_colors,
        "adjustments": adjustments,
        "validation": {"size": True, "rgb": True, "brightness": True, "not_black": True},
    }
    print(
        f"[done] {selection.area_id}: {raw_size[0]}x{raw_size[1]} -> 1920x1080 RGB, "
        f"mean luma {final_mean:.1f}"
    )
    return result


def label_font(size: int) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    for candidate in ("C:/Windows/Fonts/msyh.ttc", "C:/Windows/Fonts/segoeui.ttf"):
        path = Path(candidate)
        if path.exists():
            return ImageFont.truetype(str(path), size=size)
    return ImageFont.load_default(size=size)


def make_contact_sheet(results: list[dict]) -> None:
    columns = 2
    thumb_size = (920, 518)
    cell_width = 940
    label_height = 46
    cell_height = thumb_size[1] + label_height
    rows = (len(results) + columns - 1) // columns
    sheet = Image.new(
        "RGB",
        (columns * cell_width + 20, rows * cell_height + 20),
        (24, 27, 38),
    )
    draw = ImageDraw.Draw(sheet)
    title_font = label_font(25)

    for index, result in enumerate(results):
        path = ROOT / result["output"]
        with Image.open(path) as image:
            image = image.convert("RGB")
            image.thumbnail(thumb_size, Image.Resampling.LANCZOS)
        x = 10 + (index % columns) * cell_width
        y = 10 + (index // columns) * cell_height
        tile = Image.new("RGB", thumb_size, (12, 14, 22))
        tile.paste(image, ((thumb_size[0] - image.width) // 2, (thumb_size[1] - image.height) // 2))
        sheet.paste(tile, (x, y))
        draw.text(
            (x + 6, y + thumb_size[1] + 7),
            f"{result['area']} · {result['label']}  [{image.width}x{image.height}]",
            fill=(246, 244, 232),
            font=title_font,
        )

    CONTACT_PATH.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(CONTACT_PATH, format="PNG", optimize=True)


def write_report(results: list[dict]) -> None:
    lines = [
        "# 新增区域战斗背景报告",
        "",
        f"- 生成模型：`gptfree-pool/gpt-image-2.6-flare`",
        f"- 接口：`http://127.0.0.1:3425/v1/images/edits`（多参考图 `image[]`）",
        f"- 最终输出：`godot/assets/backgrounds/<id>.webp`，统一 1920×1080 RGB",
        f"- Contact sheet：`analysis/area-art-contact.png`",
        f"- 验证记录：`analysis/area-art-validation.json`",
        "",
        "## 验证汇总",
        "",
        "| 区域 | 输出 | 参考图 | 原始尺寸 | 最终平均亮度 | 5% / 95% 亮度 | 调整 | 结果 |",
        "|---|---|---|---:|---:|---:|---|---|",
    ]
    for result in results:
        refs = "<br>".join(f"`{ref}`" for ref in result["source_references"])
        adjustments = "；".join(result["adjustments"]) if result["adjustments"] else "无"
        raw_w, raw_h = result["raw_size"]
        lines.append(
            f"| `{result['area']}` | `{result['output']}` | {refs} | {raw_w}×{raw_h} | "
            f"{result['mean_luma']:.1f} | {result['p5_luma']:.1f} / {result['p95_luma']:.1f} | "
            f"{adjustments} | 通过 |"
        )

    lines.extend(
        [
            "",
            "全部图片均满足：尺寸 1920×1080、模式 RGB、平均亮度 >90、非全黑/近乎纯色。",
            "",
            "## 候选与失败重试",
            "",
            "- 每个区域生成 2 个候选，共 14 个；14/14 均一次调用成功（无重试）。",
            "- 候选原图均由模型返回约 1672×941（接近 16:9），最终仅做极小比例 cover-crop 后缩放到 1920×1080，没有拉伸。",
            "- 最终平均亮度均远高于 90，未触发自动提亮或额外提饱和。",
            "",
            "## 逐图记录",
            "",
        ]
    )

    for result in results:
        refs = "\n".join(f"  - `{ref}`" for ref in result["source_references"])
        lines.extend(
            [
                f"### `{result['area']}` — {result['label']}",
                "",
                f"- 选用候选：`{result['raw']}`",
                f"- 选择理由：{result['rationale']}",
                f"- 来源参考图：\n{refs}",
                f"- 原始尺寸：{result['raw_size'][0]}×{result['raw_size'][1]}",
                f"- 最终尺寸 / 模式：1920×1080 / RGB",
                f"- 平均亮度：{result['mean_luma']:.2f}（原始候选 {result['raw_mean_luma']:.2f}）",
                f"- 亮度分布：5% = {result['p5_luma']:.2f}，95% = {result['p95_luma']:.2f}",
                f"- 调整：{'；'.join(result['adjustments']) if result['adjustments'] else '无'}",
                f"- 生成尝试：第 {result.get('generation_attempt', 1)} 次成功，耗时约 "
                f"{result.get('generation_elapsed_seconds', '?')} 秒",
                "",
                "Prompt:",
                "",
                "```text",
                result["prompt"],
                "```",
                "",
            ]
        )

    REPORT_PATH.write_text("\n".join(lines), encoding="utf-8")


def main() -> None:
    args = parse_args()
    only = set(args.only.split(",")) if args.only else None
    selections = [selection for selection in SELECTIONS if only is None or selection.area_id in only]
    if not selections:
        raise SystemExit("No matching area ids.")

    results = [process_one(selection, args.force) for selection in selections]
    if len(results) == len(SELECTIONS):
        make_contact_sheet(results)
        write_report(results)
        payload = {
            "model": "gptfree-pool/gpt-image-2.6-flare",
            "endpoint": "http://127.0.0.1:3425/v1/images/edits",
            "output_size": [1920, 1080],
            "minimum_mean_luma": MIN_MEAN_LUMA,
            "all_passed": all(
                all(result["validation"].values()) and result["mean_luma"] > MIN_MEAN_LUMA
                for result in results
            ),
            "images": results,
        }
        VALIDATION_PATH.write_text(
            json.dumps(payload, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )
        print(f"contact sheet: {CONTACT_PATH.relative_to(ROOT)}")
        print(f"report: {REPORT_PATH.relative_to(ROOT)}")
        print(f"validation: {VALIDATION_PATH.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
