#!/usr/bin/env python3
# -*- coding: utf-8 -*-

"""
汇总 RT_sysdump_post_install.sh 生成的检测日志。

功能：
1. 递归扫描 /media/nvidia/TRANSFER/0-sysdump_logs/<产品型号>/*.log
2. 从日志头部提取日期、SN、产品型号、烧录申请人等信息
3. 生成：
   - sysdump_烧录统计.xlsx
   - sysdump_烧录明细.csv
4. Excel 中包含：
   - 烧录明细
   - 按日期统计
   - 按申请人统计
   - 日期-申请人统计
   - 产品型号统计

依赖：
    python3 -m pip install openpyxl

用法：
    python3 sysdump_log_statistics.py

指定日志目录：
    python3 sysdump_log_statistics.py \
        --log-root /media/nvidia/TRANSFER/0-sysdump_logs

指定输出目录：
    python3 sysdump_log_statistics.py \
        --output-dir /media/nvidia/TRANSFER/0-sysdump_logs/statistics
"""

from __future__ import annotations

import argparse
import csv
import re
import sys
from collections import defaultdict
from dataclasses import dataclass
from datetime import datetime
from pathlib import Path
from typing import Iterable, Optional


DEFAULT_LOG_ROOT = Path("/media/nvidia/TRANSFER/0-sysdump_logs")
DEFAULT_OUTPUT_SUBDIR = "statistics"

RED = "\033[31m"
GREEN = "\033[32m"
YELLOW = "\033[33m"
RESET = "\033[0m"


@dataclass(frozen=True)
class LogRecord:
    flash_datetime: datetime
    date_text: str
    time_text: str
    sn: str
    product_model: str
    applicant: str
    customer: str
    ticket: str
    hostname: str
    log_file: str


FIELD_PATTERNS = {
    "sn": re.compile(r"^\s*SN\s*:\s*(.*?)\s*$", re.IGNORECASE),
    "product_model": re.compile(
        r"^\s*(?:PRODUCT\s+MODEL|BOARD\s+MODEL)\s*:\s*(.*?)\s*$",
        re.IGNORECASE,
    ),
    "applicant": re.compile(
        r"^\s*(?:FLASH\s+APPLICANT|APPLICANT|OPERATOR)\s*:\s*(.*?)\s*$",
        re.IGNORECASE,
    ),
    "customer": re.compile(r"^\s*CUSTOMER\s*:\s*(.*?)\s*$", re.IGNORECASE),
    "ticket": re.compile(
        r"^\s*(?:TICKET/WO|TICKET|WORK\s+ORDER)\s*:\s*(.*?)\s*$",
        re.IGNORECASE,
    ),
    "hostname": re.compile(r"^\s*HOSTNAME\s*:\s*(.*?)\s*$", re.IGNORECASE),
    "date": re.compile(r"^\s*DATE\s*:\s*(.*?)\s*$", re.IGNORECASE),
}


def warn(message: str) -> None:
    print(f"{YELLOW}[WARN] {message}{RESET}", file=sys.stderr)


def error(message: str) -> None:
    print(f"{RED}[ERROR] {message}{RESET}", file=sys.stderr)


def success(message: str) -> None:
    print(f"{GREEN}[OK] {message}{RESET}")


def normalize_value(value: Optional[str], default: str = "未填写") -> str:
    if value is None:
        return default

    value = value.strip()
    if not value or value.upper() in {"N/A", "NA", "NONE", "UNKNOWN"}:
        return default
    return value


def parse_datetime_text(value: str) -> Optional[datetime]:
    value = value.strip()
    formats = (
        "%Y-%m-%d %H:%M:%S",
        "%Y/%m/%d %H:%M:%S",
        "%Y-%m-%d %H:%M",
        "%Y/%m/%d %H:%M",
        "%Y%m%d_%H%M%S",
        "%Y%m%d-%H%M%S",
        "%Y%m%d",
    )

    for fmt in formats:
        try:
            return datetime.strptime(value, fmt)
        except ValueError:
            continue
    return None


def datetime_from_filename(filename: str) -> Optional[datetime]:
    match = re.match(r"^(\d{8})[_-](\d{6})", filename)
    if match:
        return parse_datetime_text(f"{match.group(1)}_{match.group(2)}")

    match = re.match(r"^(\d{8})", filename)
    if match:
        return parse_datetime_text(match.group(1))

    return None


def parse_log_file(log_path: Path, log_root: Path) -> Optional[LogRecord]:
    fields: dict[str, str] = {}

    try:
        with log_path.open("r", encoding="utf-8", errors="replace") as file:
            # 所需字段都位于日志头部，没有必要读取完整日志。
            for line_number, line in enumerate(file, start=1):
                if line_number > 120:
                    break

                for field_name, pattern in FIELD_PATTERNS.items():
                    if field_name in fields:
                        continue

                    match = pattern.match(line)
                    if match:
                        fields[field_name] = match.group(1).strip()

    except OSError as exc:
        warn(f"无法读取日志：{log_path}：{exc}")
        return None

    flash_datetime = None
    if "date" in fields:
        flash_datetime = parse_datetime_text(fields["date"])

    if flash_datetime is None:
        flash_datetime = datetime_from_filename(log_path.name)

    if flash_datetime is None:
        try:
            flash_datetime = datetime.fromtimestamp(log_path.stat().st_mtime)
            warn(f"日志日期无法解析，使用文件修改时间：{log_path}")
        except OSError:
            warn(f"无法确定日志日期，跳过：{log_path}")
            return None

    # 产品型号优先读取日志内容；旧日志没有时使用父目录名称。
    product_model = normalize_value(fields.get("product_model"), default="")
    if not product_model:
        try:
            relative_parent = log_path.parent.relative_to(log_root)
            product_model = relative_parent.parts[0] if relative_parent.parts else "未知型号"
        except ValueError:
            product_model = log_path.parent.name or "未知型号"

    sn = normalize_value(fields.get("sn"), default="")
    if not sn:
        # 尝试从“日期_SN_申请人.log”的文件名中提取 SN。
        name_without_suffix = log_path.stem
        match = re.match(r"^\d{8}[_-]\d{6}_(.+)$", name_without_suffix)
        if match:
            remainder = match.group(1)
            sn = remainder.split("_", maxsplit=1)[0]

    if not sn:
        warn(f"没有识别到 SN，仍计入统计：{log_path}")
        sn = "未知SN"

    applicant = normalize_value(fields.get("applicant"))

    return LogRecord(
        flash_datetime=flash_datetime,
        date_text=flash_datetime.strftime("%Y-%m-%d"),
        time_text=flash_datetime.strftime("%H:%M:%S"),
        sn=sn,
        product_model=product_model,
        applicant=applicant,
        customer=normalize_value(fields.get("customer")),
        ticket=normalize_value(fields.get("ticket")),
        hostname=normalize_value(fields.get("hostname")),
        log_file=str(log_path.resolve()),
    )


def collect_records(log_root: Path, output_dir: Path) -> list[LogRecord]:
    records: list[LogRecord] = []

    for log_path in sorted(log_root.rglob("*.log")):
        # 避免误扫描统计输出目录。
        try:
            log_path.relative_to(output_dir)
            continue
        except ValueError:
            pass

        record = parse_log_file(log_path, log_root)
        if record is not None:
            records.append(record)

    records.sort(
        key=lambda item: (
            item.flash_datetime,
            item.applicant,
            item.product_model,
            item.sn,
        )
    )
    return records


def unique_sns(records: Iterable[LogRecord]) -> list[str]:
    return sorted({record.sn for record in records})


def build_group_rows(
    records: list[LogRecord],
    keys: tuple[str, ...],
) -> list[tuple[list[str], int, int, str]]:
    grouped: dict[tuple[str, ...], list[LogRecord]] = defaultdict(list)

    for record in records:
        group_key = tuple(getattr(record, key) for key in keys)
        grouped[group_key].append(record)

    rows = []
    for group_key, group_records in grouped.items():
        sns = unique_sns(group_records)
        rows.append(
            (
                list(group_key),
                len(group_records),
                len(sns),
                "、".join(sns),
            )
        )

    rows.sort(key=lambda row: tuple(row[0]))
    return rows


def write_detail_csv(records: list[LogRecord], csv_path: Path) -> None:
    headers = [
        "序号",
        "日期",
        "时间",
        "烧录申请人",
        "产品型号",
        "SN序列号",
        "客户",
        "工单/申请单",
        "主机名",
        "日志文件",
    ]

    with csv_path.open("w", encoding="utf-8-sig", newline="") as file:
        writer = csv.writer(file)
        writer.writerow(headers)

        for index, record in enumerate(records, start=1):
            writer.writerow(
                [
                    index,
                    record.date_text,
                    record.time_text,
                    record.applicant,
                    record.product_model,
                    record.sn,
                    record.customer,
                    record.ticket,
                    record.hostname,
                    record.log_file,
                ]
            )


def format_worksheet(ws, widths: dict[str, float], freeze: str = "A2") -> None:
    from openpyxl.styles import Alignment, Border, Font, PatternFill, Side

    header_fill = PatternFill("solid", fgColor="1F4E78")
    header_font = Font(color="FFFFFF", bold=True)
    thin_gray = Side(style="thin", color="D9E2F3")

    ws.freeze_panes = freeze
    ws.auto_filter.ref = ws.dimensions

    for cell in ws[1]:
        cell.fill = header_fill
        cell.font = header_font
        cell.alignment = Alignment(horizontal="center", vertical="center")
        cell.border = Border(bottom=thin_gray)

    for row in ws.iter_rows(min_row=2):
        for cell in row:
            cell.alignment = Alignment(
                vertical="top",
                wrap_text=True,
            )

    for column_letter, width in widths.items():
        ws.column_dimensions[column_letter].width = width

    ws.row_dimensions[1].height = 24


def add_detail_sheet(workbook, records: list[LogRecord]) -> None:
    ws = workbook.create_sheet("烧录明细")
    headers = [
        "序号",
        "日期",
        "时间",
        "烧录申请人",
        "产品型号",
        "SN序列号",
        "客户",
        "工单/申请单",
        "主机名",
        "日志文件",
    ]
    ws.append(headers)

    for index, record in enumerate(records, start=1):
        ws.append(
            [
                index,
                record.flash_datetime.date(),
                record.flash_datetime.time(),
                record.applicant,
                record.product_model,
                record.sn,
                record.customer,
                record.ticket,
                record.hostname,
                record.log_file,
            ]
        )

    for cell in ws["B"][1:]:
        cell.number_format = "yyyy-mm-dd"
    for cell in ws["C"][1:]:
        cell.number_format = "hh:mm:ss"

    format_worksheet(
        ws,
        {
            "A": 8,
            "B": 13,
            "C": 11,
            "D": 16,
            "E": 18,
            "F": 28,
            "G": 18,
            "H": 18,
            "I": 18,
            "J": 65,
        },
    )


def add_summary_sheet(
    workbook,
    title: str,
    records: list[LogRecord],
    keys: tuple[str, ...],
    key_headers: tuple[str, ...],
) -> None:
    ws = workbook.create_sheet(title)
    ws.append([*key_headers, "日志数量", "设备数量（SN去重）", "SN序列号"])

    for key_values, log_count, device_count, sn_text in build_group_rows(records, keys):
        ws.append([*key_values, log_count, device_count, sn_text])

    widths = {}
    for index in range(1, len(key_headers) + 1):
        letter = ws.cell(row=1, column=index).column_letter
        widths[letter] = 18

    log_count_col = ws.cell(row=1, column=len(key_headers) + 1).column_letter
    device_count_col = ws.cell(row=1, column=len(key_headers) + 2).column_letter
    sn_col = ws.cell(row=1, column=len(key_headers) + 3).column_letter

    widths[log_count_col] = 12
    widths[device_count_col] = 20
    widths[sn_col] = 70

    format_worksheet(ws, widths)


def add_overview_sheet(workbook, records: list[LogRecord]) -> None:
    from openpyxl.styles import Alignment, Font, PatternFill

    ws = workbook.create_sheet("统计总览", 0)

    total_logs = len(records)
    total_devices = len(unique_sns(records))
    total_dates = len({record.date_text for record in records})
    total_applicants = len(
        {record.applicant for record in records if record.applicant != "未填写"}
    )
    total_models = len({record.product_model for record in records})

    ws["A1"] = "烧录检测日志统计总览"
    ws["A1"].font = Font(size=18, bold=True, color="FFFFFF")
    ws["A1"].fill = PatternFill("solid", fgColor="1F4E78")
    ws["A1"].alignment = Alignment(horizontal="center", vertical="center")
    ws.merge_cells("A1:E1")
    ws.row_dimensions[1].height = 32

    cards = [
        ("日志总数", total_logs),
        ("设备数量（SN去重）", total_devices),
        ("涉及日期", total_dates),
        ("已填写申请人数", total_applicants),
        ("产品型号数", total_models),
    ]

    for column, (label, value) in enumerate(cards, start=1):
        label_cell = ws.cell(row=3, column=column)
        value_cell = ws.cell(row=4, column=column)

        label_cell.value = label
        label_cell.font = Font(bold=True, color="FFFFFF")
        label_cell.fill = PatternFill("solid", fgColor="5B9BD5")
        label_cell.alignment = Alignment(horizontal="center")

        value_cell.value = value
        value_cell.font = Font(size=18, bold=True)
        value_cell.alignment = Alignment(horizontal="center")

        ws.column_dimensions[label_cell.column_letter].width = 22

    ws["A7"] = "说明"
    ws["A7"].font = Font(bold=True)
    ws["A8"] = (
        "“日志总数”表示识别到的日志文件数量；"
        "“设备数量”按 SN 去重。同一 SN 若存在多份日志，只计为一台设备。"
    )
    ws.merge_cells("A8:E9")
    ws["A8"].alignment = Alignment(wrap_text=True, vertical="top")


def write_excel(records: list[LogRecord], xlsx_path: Path) -> None:
    try:
        from openpyxl import Workbook
    except ImportError:
        error("未安装 openpyxl，无法生成 Excel 文件。")
        print("请执行：python3 -m pip install openpyxl", file=sys.stderr)
        return

    workbook = Workbook()
    default_sheet = workbook.active
    workbook.remove(default_sheet)

    add_overview_sheet(workbook, records)
    add_detail_sheet(workbook, records)

    add_summary_sheet(
        workbook,
        "按日期统计",
        records,
        keys=("date_text",),
        key_headers=("日期",),
    )
    add_summary_sheet(
        workbook,
        "按申请人统计",
        records,
        keys=("applicant",),
        key_headers=("烧录申请人",),
    )
    add_summary_sheet(
        workbook,
        "日期-申请人统计",
        records,
        keys=("date_text", "applicant"),
        key_headers=("日期", "烧录申请人"),
    )
    add_summary_sheet(
        workbook,
        "产品型号统计",
        records,
        keys=("product_model",),
        key_headers=("产品型号",),
    )

    workbook.save(xlsx_path)
    success(f"Excel 已生成：{xlsx_path}")


def print_console_summary(records: list[LogRecord]) -> None:
    print()
    print("=" * 78)
    print("按日期 / 申请人统计")
    print("=" * 78)

    rows = build_group_rows(records, ("date_text", "applicant"))
    if not rows:
        print("没有可显示的记录。")
        return

    for key_values, log_count, device_count, sn_text in rows:
        date_text, applicant = key_values
        print(
            f"{date_text} | 申请人：{applicant} | "
            f"设备：{device_count} 台 | 日志：{log_count} 份"
        )
        print(f"  SN：{sn_text}")


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="统计 RT_sysdump_post_install.sh 生成的检测日志。"
    )
    parser.add_argument(
        "--log-root",
        type=Path,
        default=DEFAULT_LOG_ROOT,
        help=f"日志根目录，默认：{DEFAULT_LOG_ROOT}",
    )
    parser.add_argument(
        "--output-dir",
        type=Path,
        default=None,
        help="统计文件输出目录，默认：<日志根目录>/statistics",
    )
    parser.add_argument(
        "--xlsx-name",
        default="sysdump_烧录统计.xlsx",
        help="Excel 文件名",
    )
    parser.add_argument(
        "--csv-name",
        default="sysdump_烧录明细.csv",
        help="CSV 文件名",
    )
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    log_root = args.log_root.expanduser().resolve()
    output_dir = (
        args.output_dir.expanduser().resolve()
        if args.output_dir is not None
        else log_root / DEFAULT_OUTPUT_SUBDIR
    )

    if not log_root.is_dir():
        error(f"日志目录不存在：{log_root}")
        return 2

    try:
        output_dir.mkdir(parents=True, exist_ok=True)
    except OSError as exc:
        error(f"无法创建输出目录：{output_dir}：{exc}")
        return 3

    records = collect_records(log_root, output_dir)

    if not records:
        error(f"没有在以下目录中找到有效日志：{log_root}")
        return 4

    csv_path = output_dir / args.csv_name
    xlsx_path = output_dir / args.xlsx_name

    write_detail_csv(records, csv_path)
    success(f"CSV 已生成：{csv_path}")

    write_excel(records, xlsx_path)
    print_console_summary(records)

    print()
    success(f"共识别 {len(records)} 份日志，涉及 {len(unique_sns(records))} 个不同 SN。")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
