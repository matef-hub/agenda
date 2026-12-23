#!/usr/bin/env python3
"""Build a sample agenda database so screenshots show the app with real entries.

The schema mirrors lib/core/database/database_helper.dart (version 2).
All names here are invented; no real client data is used.
"""
import os
import sqlite3
from datetime import date, timedelta

OUT = os.environ.get("SEED_DB", "/tmp/judicial_agenda.db")
if os.path.exists(OUT):
    os.remove(OUT)

db = sqlite3.connect(OUT)
c = db.cursor()

c.executescript(
    """
    CREATE TABLE sessions (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      court_name TEXT NOT NULL,
      circuit TEXT NOT NULL,
      case_number TEXT NOT NULL,
      case_year INTEGER NOT NULL,
      client_name TEXT NOT NULL,
      client_capacity TEXT,
      opponent_name TEXT NOT NULL,
      opponent_capacity TEXT,
      previous_session TEXT,
      decision TEXT,
      notes TEXT,
      session_date TEXT NOT NULL,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL
    );
    CREATE TABLE personal_info (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT, home_address TEXT, office_address TEXT, home_tel TEXT,
      office_tel TEXT, mobile TEXT, id_card_no TEXT, passport_no TEXT,
      car_license_no TEXT, driving_license_no TEXT, bank_account_no TEXT,
      credit_card_no TEXT, email TEXT, updated_at TEXT NOT NULL
    );
    CREATE TABLE powers_of_attorney (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      client_name TEXT NOT NULL,
      poa_number TEXT NOT NULL,
      notarization_office TEXT,
      poa_type TEXT,
      poa_date TEXT,
      notes TEXT,
      created_at TEXT NOT NULL
    );
    CREATE TABLE bailiff_papers (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      reference_number TEXT NOT NULL,
      bailiffs_office TEXT NOT NULL,
      client_name TEXT NOT NULL,
      delivery_date TEXT,
      hearing_date TEXT,
      status TEXT,
      notes TEXT,
      created_at TEXT NOT NULL
    );
    CREATE TABLE admin_notes (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      title TEXT,
      content TEXT NOT NULL,
      is_completed INTEGER DEFAULT 0,
      note_date TEXT NOT NULL,
      created_at TEXT NOT NULL
    );
    CREATE INDEX IF NOT EXISTS idx_sessions_date ON sessions(session_date);
    CREATE INDEX IF NOT EXISTS idx_admin_date ON admin_notes(note_date);
    CREATE INDEX IF NOT EXISTS idx_poa_client ON powers_of_attorney(client_name);
    """
)

today = date.today()
now = today.isoformat() + "T09:00:00.000"


def d(offset):
    return (today + timedelta(days=offset)).isoformat() + "T09:30:00.000"


sessions = [
    # court, circuit, case no, year, client, capacity, opponent, capacity,
    # previous, decision, notes, date
    ("محكمة الإسكندرية الابتدائية", "الدائرة الثالثة — مدني كلي", "1452", 2026,
     "أحمد محمود السيد", "مدعي", "شركة النيل للتجارة والتوريدات", "مدعى عليها",
     "جلسة 9 ديسمبر 2026 — تقديم مستندات", "حجز للحكم", "أصل التوكيل رقم 3312 لسنة 2026", d(0)),
    ("محكمة استئناف الإسكندرية", "الدائرة السابعة — مدني", "88", 2026,
     "ورثة محمد عبد الرحمن", "مستأنفون", "بنك الإسكندرية", "مستأنف ضدهم",
     "جلسة 2 ديسمبر 2026 — إيداع مذكرة", "تأجيل للإطلاع", "مذكرة الدفاع جاهزة للمراجعة", d(0)),
    ("محكمة سيدي بشر الجزئية", "الدائرة الأولى — جنح", "2210", 2026,
     "مصطفى كامل حسن", "متهم", "النيابة العامة", "سلطة الاتهام",
     "جلسة 10 ديسمبر 2026 — سماع الشهود", "تأجيل لسماع باقي الشهود", "", d(1)),
    ("محكمة الإسكندرية الابتدائية", "الدائرة الحادية عشرة — أسرة", "731", 2026,
     "سارة إبراهيم فؤاد", "مدعية", "كريم سمير عبد الله", "مدعى عليه",
     "جلسة 7 ديسمبر 2026 — إعلان", "تأجيل لإعلان الخصم", "تحضير حافظة مستندات", d(2)),
    ("محكمة الدخيلة الجزئية", "الدائرة الثانية — مدني", "514", 2026,
     "هشام فتحي عبد العال", "مدعي", "ورثة سعيد جبر", "مدعى عليهم",
     "جلسة 30 نوفمبر 2026 — مرافعة", "حجز للحكم", "", d(4)),
    ("محكمة الإسكندرية الابتدائية", "الدائرة الثالثة — مدني كلي", "1452", 2026,
     "أحمد محمود السيد", "مدعي", "شركة النيل للتجارة والتوريدات", "مدعى عليها",
     "جلسة 12 نوفمبر 2026 — تقديم حافظة", "تأجيل لتقديم المستندات", "الجلسة السابقة لنفس الدعوى", d(-30)),
]
c.executemany(
    """INSERT INTO sessions (court_name, circuit, case_number, case_year,
        client_name, client_capacity, opponent_name, opponent_capacity,
        previous_session, decision, notes, session_date, created_at, updated_at)
       VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?)""",
    [s + (now, now) for s in sessions],
)

poas = [
    ("أحمد محمود السيد", "3312", "مكتب توثيق سيدي بشر", "توكيل عام في القضايا",
     "2026-02-18", "ساري — يفيد في الدعوى 1452 لسنة 2026"),
    ("سارة إبراهيم فؤاد", "1874", "مكتب توثيق محرم بك", "توكيل خاص",
     "2026-03-04", "خاص بدعوى الأسرة 731 لسنة 2026"),
    ("هشام فتحي عبد العال", "2609", "مكتب توثيق الدخيلة", "توكيل عام في القضايا",
     "2025-11-27", ""),
    ("ورثة محمد عبد الرحمن", "1145", "مكتب توثيق سموحة", "توكيل من الورثة",
     "2026-01-09", "إقرار الورثة مرفق"),
]
c.executemany(
    """INSERT INTO powers_of_attorney (client_name, poa_number, notarization_office,
        poa_type, poa_date, notes, created_at) VALUES (?,?,?,?,?,?,?)""",
    [p + (now,) for p in poas],
)

bailiffs = [
    ("4571", "مكتب محضري الإسكندرية", "أحمد محمود السيد", d(-6), d(0),
     "تم التسليم", "أصل الإعلان بحافظة المستندات"),
    ("5102", "مكتب محضري سيدي بشر", "سارة إبراهيم فؤاد", d(-3), d(2),
     "جارٍ التسليم", ""),
    ("5298", "مكتب محضري الدخيلة", "هشام فتحي عبد العال", None, d(4),
     "لم يتم التسليم بعد", "متابعة مع المحضر"),
]
c.executemany(
    """INSERT INTO bailiff_papers (reference_number, bailiffs_office, client_name,
        delivery_date, hearing_date, status, notes, created_at)
       VALUES (?,?,?,?,?,?,?,?)""",
    [b + (now,) for b in bailiffs],
)

notes = [
    ("تجديد رخصة المحاماة", "تجديد رخصة المحاماة من النقابة العامة قبل نهاية الشهر.", 0, d(0)),
    ("مذكرة دفاع — استئناف 88", "مراجعة مذكرة الدفاع وإيداعها قبل جلسة الدائرة السابعة.", 0, d(1)),
    ("سداد أمانة الخبير", "سداد أمانة الخبير في الدعوى 514 لسنة 2026 بقلم الكتاب.", 0, d(3)),
    ("استلام شهادة التوثيق", "استلام توكيل 1874 من مكتب توثيق محرم بك.", 1, d(-2)),
]
c.executemany(
    """INSERT INTO admin_notes (title, content, is_completed, note_date, created_at)
       VALUES (?,?,?,?,?)""",
    [n + (now,) for n in notes],
)

c.execute("PRAGMA user_version = 2")
db.commit()
db.close()
print("seed db written to", OUT)
