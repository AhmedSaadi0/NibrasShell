#!/bin/bash

# تحديد اسم الملف مع الوقت والتاريخ
LOG_FILE="$HOME/hypr_crash_report_$(date +%Y%m%d_%H%M%S).txt"

{
    echo "=== JUMPING TO RESCUE ==="
    echo "Report generated at: $(date)"
    echo ""

    echo "-------------------------------------------"
    echo "1. SYSTEMD FAILED UNITS (خدمات فشلت)"
    echo "-------------------------------------------"
    systemctl --user list-units --failed 2>&1

    echo ""
    echo "-------------------------------------------"
    echo "2. XDG PORTAL PROCESSES (هل هناك تضارب؟)"
    echo "-------------------------------------------"
    pgrep -af xdg-desktop-portal 2>&1

    echo ""
    echo "-------------------------------------------"
    echo "3. PORTAL SERVICE STATUS (حالة الخدمات)"
    echo "-------------------------------------------"
    systemctl --user status xdg-desktop-portal* --no-pager 2>&1

    echo ""
    echo "-------------------------------------------"
    echo "4. CRITICAL ERRORS (آخر دقيقتين)"
    echo "-------------------------------------------"
    # يجلب الأخطاء الحرجة التي حدثت في آخر دقيقتين فقط
    journalctl --user --since "2 minutes ago" -p 3 --no-pager 2>&1

    echo ""
    echo "-------------------------------------------"
    echo "5. HYPRLAND LOG (آخر ما قاله هيبرلاند)"
    echo "-------------------------------------------"
    # يجلب آخر ملف لوق لهيبرلاند
    LATEST_LOG=$(find "$XDG_RUNTIME_DIR/hypr" -maxdepth 1 -name '*.log' -printf '%T@ %p\n' 2>/dev/null | sort -rn | head -n 1 | cut -d' ' -f2-)
    HYPR_LOG="/tmp/hypr/${LATEST_LOG}/hyprland.log"
    if [ -f "$HYPR_LOG" ]; then
        tail -n 50 "$HYPR_LOG"
    else
        echo "Hyprland log not found!"
    fi

    echo ""
} >"$LOG_FILE" 2>&1

echo "DONE! Saved to $LOG_FILE"
# إرسال إشعار لك بأن الملف تم حفظه (إذا كان الإشعار يعمل)
notify-send "Debug Saved" "File: $LOG_FILE"
