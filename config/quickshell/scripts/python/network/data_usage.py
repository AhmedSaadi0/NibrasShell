import argparse
import json
import os
import subprocess
import sys
from datetime import date, datetime
from pathlib import Path

_python_root = str(Path(__file__).resolve().parent.parent)
if _python_root not in sys.path:
    sys.path.insert(0, _python_root)
import xdg_paths  # noqa: E402


def get_data_usage(interface, start_date_str, end_date_str):
    """
    يعرض استهلاك البيانات لفترة محددة بصيغة JSON.
    مبني على الهيكل الفعلي لمخرجات vnstat لضمان الدقة.
    """
    result = {}

    try:
        start_date = datetime.strptime(start_date_str, "%Y-%m-%d").date()
        end_date = datetime.strptime(end_date_str, "%Y-%m-%d").date()

        command = ["vnstat", "--json", "d", "-i", interface]
        proc = subprocess.run(
            command, capture_output=True, text=True, check=True
        )
        vnstat_data = json.loads(proc.stdout)

        target_interface_data = None
        # في JSON، اسم الواجهة هو 'name' وليس 'id' كما هو متوقع في بعض الإصدارات
        for iface_object in vnstat_data.get("interfaces", []):
            if iface_object.get("name") == interface:
                target_interface_data = iface_object
                break

        if not target_interface_data:
            raise KeyError(
                f"لم يتم العثور على بيانات للواجهة '{interface}' في مخرجات vnstat."
            )

        days_list = target_interface_data.get("traffic", {}).get("day", [])

        total_rx = 0
        total_tx = 0

        for day_data in days_list:
            day_date_obj = date(
                day_data["date"]["year"],
                day_data["date"]["month"],
                day_data["date"]["day"],
            )

            if start_date <= day_date_obj <= end_date:
                total_rx += day_data.get("rx", 0)
                total_tx += day_data.get("tx", 0)

        result = {
            "status": "success",
            "interface": interface,
            "period": {"start": start_date_str, "end": end_date_str},
            "usage_bytes": {
                "received": total_rx,
                "sent": total_tx,
                "total": total_rx + total_tx,
            },
        }

    except FileNotFoundError:
        result = {"status": "error", "message": "أداة 'vnstat' غير مثبتة."}
    except subprocess.CalledProcessError as e:
        result = {
            "status": "error",
            "message": f"فشل أمر vnstat: {e.stderr.strip()}.",
        }
    except (json.JSONDecodeError, KeyError) as e:
        result = {
            "status": "error",
            "message": f"فشل في تحليل المخرجات أو العثور على البيانات: {e}",
        }
    except ValueError:
        result = {
            "status": "error",
            "message": "صيغة التاريخ غير صحيحة. يرجى استخدام YYYY-MM-DD.",
        }
    except Exception as e:
        result = {"status": "error", "message": f"حدث خطأ غير متوقع: {str(e)}"}

    print(json.dumps(result, indent=2, ensure_ascii=False))
    if result.get("status") == "error":
        sys.exit(1)


def get_app_breakdown(interface, start_date_str, end_date_str, db_path, top=15):
    """
    per-app breakdown للشهر باستخدام vnstat + nethogs ratios.
    """
    result = {}

    try:
        from live_usage import (
            calculate_app_ratios_from_db,
            estimate_per_app_from_vnstat,
            get_vnstat_daily,
        )

        vnstat_totals = get_vnstat_daily(interface, start_date_str, end_date_str)

        if vnstat_totals is None:
            result = {
                "status": "error",
                "message": f"لم يتم العثور على بيانات vnstat للواجهة '{interface}'.",
            }
            print(json.dumps(result, indent=2, ensure_ascii=False))
            sys.exit(1)
            return

        start_date = datetime.strptime(start_date_str, "%Y-%m-%d").date()
        end_date = datetime.strptime(end_date_str, "%Y-%m-%d").date()
        start_ts = int(start_date.strftime("%s"))
        end_ts = int(end_date.strftime("%s")) + 86400

        app_ratios = calculate_app_ratios_from_db(
            db_path, start_ts, end_ts, interface
        )

        per_app = estimate_per_app_from_vnstat(vnstat_totals, app_ratios, top)

        result = {
            "status": "success",
            "interface": interface,
            "period": {"start": start_date_str, "end": end_date_str},
            "totals": {
                "received": vnstat_totals["rx_bytes"],
                "sent": vnstat_totals["tx_bytes"],
                "total": vnstat_totals["total_bytes"],
            },
            "apps": per_app,
            "source": "vnstat+nethogs",
        }

    except ImportError:
        result = {
            "status": "error",
            "message": "live_usage.py not found or missing functions.",
        }
    except Exception as e:
        result = {"status": "error", "message": f"حدث خطأ غير متوقع: {str(e)}"}

    print(json.dumps(result, indent=2, ensure_ascii=False))
    if result.get("status") == "error":
        sys.exit(1)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(
        description="عرض استهلاك البيانات بصيغة JSON."
    )

    today = date.today()
    start_of_month = today.replace(day=1).strftime("%Y-%m-%d")
    today_str = today.strftime("%Y-%m-%d")

    parser.add_argument(
        "-m",
        "--mode",
        choices=["total", "app-breakdown"],
        default="total",
        help="total: monthly totals only, app-breakdown: per-app vnstat+nethogs",
    )
    parser.add_argument(
        "-i",
        "--interface",
        required=True,
        help="اسم الواجهة (مثال: wlp0s20f3).",
    )
    parser.add_argument(
        "-s",
        "--start-date",
        default=start_of_month,
        help="تاريخ البدء (YYYY-MM-DD).",
    )
    parser.add_argument(
        "-e",
        "--end-date",
        default=today_str,
        help="تاريخ الانتهاء (YYYY-MM-DD).",
    )
    parser.add_argument(
        "--top",
        type=int,
        default=15,
        help="Top N apps in app-breakdown mode.",
    )
    parser.add_argument(
        "--db-path",
        type=str,
        default="",
        help="SQLite db path for app-breakdown mode.",
    )

    args = parser.parse_args()

    if args.mode == "app-breakdown":
        db_path = args.db_path or str(
            xdg_paths.xdg_data_home()
            / "nibrasshell"
            / "network_usage"
            / "live_usage.sqlite"
        )
        get_app_breakdown(
            args.interface, args.start_date, args.end_date, db_path, args.top
        )
    else:
        get_data_usage(args.interface, args.start_date, args.end_date)
