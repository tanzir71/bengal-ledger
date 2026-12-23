#!/usr/bin/env python3
"""Builds docs/index.html and docs/bn.html, the cut-down WOFF2 fonts, the
WebP phone pictures and the favicon.

The page follows handover/07-landing-page.md and the two pictures in
handover/landing/: their words, their order and their layout. The figures of
the bar come from handover/data/demo-month.json, and the providers of each
country from handover/data/markets.json, so the page cannot drift from them.

Nothing in docs/ asks anyone else's server for anything.
Set RELEASED to True only once the release file answers 200 without a sign-in.
Set PLAY_URL only once the Google Play listing is live. Only the owner does.
"""

import json
from pathlib import Path
import shutil
from PIL import Image, ImageDraw
from fontTools.subset import main as subset_main

ROOT = Path(__file__).resolve().parent.parent
DOCS = ROOT / "docs"
FONTS_OUT = DOCS / "fonts"
IMG_OUT = DOCS / "img"

# Flip RELEASED to True only when the signed GitHub release APK exists and answers 200.
RELEASED = False
# Set PLAY_URL only when Google Play listing is live.
PLAY_URL = ""

VERSION = "2.1.0"
APK_SIZE = "54 MB"
APK_URL = "https://github.com/tanzir71/bengal-ledger/releases/latest/download/bengal-ledger.apk"
REPO_URL = "https://github.com/tanzir71/bengal-ledger"
AUTHOR_URL = "https://tanziro.com"

# The five phone pictures: the app's own screens at two pixels to one, drawn
# and compared by test/m9_bangla_dark_release_test.dart.
PICTURES = ("home", "cash-flow-dark", "cash-flow", "spending", "trend")


def build_fonts() -> None:
    FONTS_OUT.mkdir(parents=True, exist_ok=True)
    shutil.copy2(ROOT / "assets" / "fonts" / "OFL.txt", FONTS_OUT / "OFL.txt")
    # Basic Latin + Latin-1 punctuation + Bangla block + Taka sign (U+09F3) + true minus (U+2212) + hair space (U+200A)
    unicodes = "U+0020-007E,U+00A0-00FF,U+0980-09FF,U+200A,U+2013-2014,U+2018-201D,U+2026,U+2212"
    for name in ("AnekBangla-Regular", "AnekBangla-Medium"):
        src = ROOT / "assets" / "fonts" / f"{name}.ttf"
        dst = FONTS_OUT / f"{name}.woff2"
        subset_main([
            str(src),
            f"--output-file={dst}",
            "--flavor=woff2",
            f"--unicodes={unicodes}",
            "--layout-features=*",
        ])


def build_images() -> None:
    IMG_OUT.mkdir(parents=True, exist_ok=True)
    for name in PICTURES:
        src = ROOT / "test" / "goldens" / "landing" / f"{name}.png"
        with Image.open(src) as im:
            # A flat screen is smaller without loss than with it.
            im.save(IMG_OUT / f"{name}.webp", format="WEBP", lossless=True, method=6)


# ---------------------------------------------------------------------------
# Figures

_BN_DIGITS = str.maketrans("0123456789", "০১২৩৪৫৬৭৮৯")


def lakh(minor: int) -> str:
    """An amount as Bangladesh writes it: 62,196.00."""
    whole, frac = divmod(abs(minor), 100)
    digits = str(whole)
    if len(digits) > 3:
        head, tail = digits[:-3], digits[-3:]
        parts = []
        while len(head) > 2:
            parts.insert(0, head[-2:])
            head = head[:-2]
        if head:
            parts.insert(0, head)
        digits = ",".join(parts) + "," + tail
    return f"{digits}.{frac:02d}"


def debit_split() -> dict:
    """The December debit messages of the demo month, from the fixture."""
    data = json.loads((ROOT / "handover" / "data" / "demo-month.json").read_text(encoding="utf-8"))
    d = data["expect"]["debitMessages"]
    total = d["totalMinor"]
    parts = [d["spentMinor"], d["movedMinor"], d["savedMinor"], d["lentMinor"]]
    return {
        "total": total,
        "parts": parts,
        "share": [round(p * 100 / total, 2) for p in parts],
        "rel": [round(p * 100 / max(parts), 2) for p in parts],
    }


def markets() -> list:
    data = json.loads((ROOT / "handover" / "data" / "markets.json").read_text(encoding="utf-8"))
    return data["markets"]


# ---------------------------------------------------------------------------
# Words. English is the words of the pictures in handover/landing/, with the
# changes handover/07 lists for part two. Bangla says the same, in the tone of
# screen 18, with the app's own words for its own things.

# The order of the eight senders in the pictures, in two columns of four.
BD_SENDERS = ["bKash", "Nagad", "Pathao Pay", "DBBL", "EBL", "City Bank and AMEX", "Al-Arafah", "Midland"]
# The app's own Bangla names for them (lib/parsing/packs/bd/bd_pack.dart).
BD_SENDERS_BN = {
    "bKash": "বিকাশ",
    "Nagad": "নগদ",
    "Pathao Pay": "পাঠাও পে",
    "DBBL": "ডিবিবিএল",
    "EBL": "ইবিএল",
    "City Bank and AMEX": "সিটি ব্যাংক ও অ্যামেক্স",
    "Al-Arafah": "আল-আরাফাহ",
    "Midland": "মিডল্যান্ড",
}
COUNTRY_BN = {
    "Bangladesh": "বাংলাদেশ",
    "India": "ভারত",
    "Kenya": "কেনিয়া",
    "Nigeria": "নাইজেরিয়া",
    "South Africa": "দক্ষিণ আফ্রিকা",
    "Pakistan": "পাকিস্তান",
    "Philippines": "ফিলিপাইন",
}

# The four messages of the table. The message is the SMS as it came, so it is
# the same in both languages. `kw` marks the words the reader used.
MESSAGES = [
    {
        "day": 18,
        "msg": "You have received Cashback <kw>Tk 67.30</kw> for Payment to <kw>SHWAPNO</kw>. <kw>Balance Tk 7,967.30</kw>.",
        "entry": {"en": "Cashback", "bn": "ক্যাশব্যাক"},
        "title": {"en": "Shwapno, cashback", "bn": "Shwapno, ক্যাশব্যাক"},
        "change": 6730,
        "should": 796730,
        "says": 796730,
    },
    {
        "day": 19,
        "msg": "Payment <kw>Tk 780.00</kw> to <kw>PATHAO</kw> successful. Fee Tk 0.00. <kw>Balance Tk 7,187.30</kw>.",
        "entry": {"en": "Transport", "bn": "যাতায়াত"},
        "title": {"en": "Pathao, transport", "bn": "Pathao, যাতায়াত"},
        "change": -78000,
        "should": 718730,
        "says": 718730,
    },
    {
        "day": 21,
        "msg": "Send Money <kw>Tk 2,000.00</kw> to <kw>01712****40</kw> successful. <kw>Fee Tk 5.00</kw>. <kw>Balance Tk 4,862.30</kw>.",
        "entry": {"en": "Ma, family", "bn": "মা, পরিবার"},
        "title": {"en": "Ma, family", "bn": "মা, পরিবার"},
        "change": -200500,
        "should": 518230,
        "says": 486230,
    },
    {
        "day": 22,
        "msg": "Payment <kw>Tk 460.00</kw> to <kw>CHALDAL</kw> successful. Fee Tk 0.00. <kw>Balance Tk 4,402.30</kw>.",
        "entry": {"en": "Groceries", "bn": "বাজার"},
        "title": {"en": "Chaldal, groceries", "bn": "Chaldal, বাজার"},
        "change": -46000,
        "should": 440230,
        "says": 440230,
    },
]

WORDS = {
    "en": {
        "title": "Bengal Ledger: the ledger that checks itself against your bank",
        "description": "An Android ledger built from the payment SMS already on your phone. It checks every printed balance and has no internet permission.",
        "name": "Bengal Ledger",
        "nav_label": "Parts of this page",
        "nav": ["How it checks", "Reports", "Privacy", "Install"],
        "download": "Download",
        "download_android": "Download for Android",
        "play": "Get it on Google Play",
        "see_checks": "See how it checks",
        "not_out": "The first public build is not out yet.",
        "version_line": "Version {version}, {size}",
        "h1": "The ledger that checks itself against your bank",
        "lead": "For anyone whose payments are confirmed by SMS. Bengal Ledger reads the payment SMS already on your phone, works out what you have in every account, and shows you any money that no message explains. Tested in Bangladesh. It reads, and asks first, in India, Kenya, Nigeria and South Africa, and is learning Pakistan and the Philippines.",
        "facts": [
            ("Runs", "Entirely on your phone"),
            ("Internet permission", "None"),
            ("Languages", 'English, <span lang="bn">বাংলা</span>'),
            ("Needs", "Android 7 or newer"),
            ("Code", "Public on GitHub"),
        ],
        "alt": {
            "home": "The Home screen: a total balance of 83,761.80 taka, its line through December, four accounts, and three messages that need a quick look.",
            "cash-flow-dark": "The Cash flow report in the dark theme: December from its opening balance to its closing balance, step by step.",
            "cash-flow": "The Cash flow report: opening balance, money in, spent, saved, lent, 320.00 not explained and the closing balance, with last month beside each.",
            "spending": "The Spending report: 33,878.70 spent by 22 December against November, and every category in its group.",
            "trend": "The Trend report: money in beside spending for six months, and what was left in each.",
        },
        "checks_h2": "It does the sum your bank leaves to you",
        "checks_p": "Most payment SMS end with a balance. Bengal Ledger compares it with what the entries say, message by message.",
        "table_caption": "Four messages from bKash, the balance each should leave, and the balance bKash printed",
        "th": ["Date", "Message from bKash", "Entry", "Change", "Should be", "bKash says", "Check"],
        "month_short": "Dec",
        "matches": "Matches",
        "gap_text": "left bKash between 19 and 21 December and no message says why. The ledger asks you what it was, and keeps it out of your spending until you answer.",
        "own_h2": "Moving your own money is not spending",
        "own_p": "Bank to wallet, cash out and ATM all send a debit SMS. Add them up and spending can look twice its size. The ledger pairs both sides and counts only the charge.",
        "own_sum": "{total} left these accounts in December. {spent} of it was spent.",
        "own_label": "Every debit message of December, by what it was",
        "split": ["Spent", "Moved between your accounts", "Saved", "Lent"],
        "reports_h2": "A full set of accounts, every month",
        "reports_p": "Opening balance to closing balance, with last month beside it. Tap a figure for the entries behind it, and an entry for its original message.",
        "reports_label": "Three reports",
        "reports": [
            ("cash-flow", "Cash flow", "What came in, what went where, and what is left."),
            ("spending", "Spending", "Fixed costs, everyday costs, and the change since last month."),
            ("trend", "Trend", "Six months, a year, or everything your messages remember."),
        ],
        "inside_h2": "Also inside",
        "inside_left": [
            ("Coming up", "Rent and bills found from past payments, parcels you add, and about what will be left after them."),
            ("People and dues", "Who owes you, who you owe, and for how long."),
            ("Charges", "Every cash-out and send-money fee, added up for the month and the year."),
            ("Search", "Type “pathao over 300” and get the payments and their total."),
            ("Without SMS access", "Share a message to it, paste one, or bring in a statement, when you would rather not let it read your SMS."),
            ("New messages", "Show it the amount, the balance and the name in a message it has not seen. It reads the next one itself."),
        ],
        "inside_right": [
            ("Statements", "PDF or spreadsheet for a month, a range, or July to June."),
            ("Cash", "Tell it once what is in your hand. ATM and cash-out add to it."),
            ("Backup", "One file, locked with your passphrase, kept where you choose."),
            ("Bangla", "The whole app, with Bangla digits and dates."),
            ("What it can do", "A screen that shows what the app is allowed to do, read from Android itself."),
        ],
        "privacy_h2": "It cannot go online",
        "privacy_p": "Android only lets an app use the internet if it asks for that permission. Bengal Ledger does not ask, so nothing it reads can leave your phone unless you send it.",
        "check_h3": "Check it yourself",
        "check_p": "Open App info for Bengal Ledger, then Permissions, the three dots, and All permissions. Network access is not in the list. Names differ a little between phones. The app shows the same list itself, in Settings under “What this app can do”. The code is on GitHub too, so anyone can read what it does.",
        "happens": [
            ("Payment SMS", "Read, and written into your ledger with the original kept beside it."),
            ("Codes and offers", "Skipped. Never saved."),
            ("Personal messages", "Checked on the phone, then skipped. Never saved."),
            ("Unknown banks", "Never guessed. You are asked first."),
            ("Ads and accounts", "There are none."),
        ],
        "reads_h2": "Messages it knows on day one",
        "reads_p": "For any other bank, the app shows you the first message, asks whose account it is, and remembers your answer.",
        "reads_tested": "Bangladesh, tested",
        "reads_proving": "Reads, and asks first",
        "reads_learning": "Learning",
        "independent": "Bengal Ledger is independent. It is not made by, or linked to, any bank or wallet named here.",
        "install_h2": "Install it by hand, in three steps",
        "steps": [
            ("Download and open the file", "Your browser asks if it may install apps. Allow it for this one."),
            ("Allow SMS", "If Android holds it back, open App info, tap the three dots, then Allow restricted settings."),
            ("Say what cash you have", "It is the one thing no message knows. Your ledger is ready."),
        ],
        "install_note": "The file comes from the releases page on GitHub. Already using version 1? Install over it. Your ledger moves across, and a copy of the old one is kept.",
        "install_note_play": "The file comes from the releases page on GitHub, not the Play Store. Already using version 1? Install over it. Your ledger moves across, and a copy of the old one is kept.",
        "play_protect": "If your phone refuses to install it, Google Play Protect is stopping an app from outside the Play Store that asks to read SMS. Use the Play Store version.",
        "foot": 'Bengal Ledger, a tool by <a href="{author}">tanziro.com</a>.',
        "foot_code": '<a href="{repo}">Code on GitHub</a>.',
        "foot_note": "Every figure on this page is a made-up month.",
        "other_lang": ("bn.html", "bn", "বাংলা"),
    },
    "bn": {
        "title": "বেঙ্গল লেজার: যে খাতা ব্যাংকের সঙ্গে নিজেই মিলিয়ে দেখে",
        "description": "আপনার ফোনে থাকা পেমেন্ট এসএমএস থেকে তৈরি অ্যান্ড্রয়েডের হিসাবের খাতা। এটি প্রতিটি ছাপা ব্যালেন্স মিলিয়ে দেখে, আর এর ইন্টারনেট অনুমতি নেই।",
        "name": "বেঙ্গল লেজার",
        "nav_label": "এই পাতার অংশ",
        "nav": ["কীভাবে মেলায়", "হিসাব", "গোপনীয়তা", "ইনস্টল"],
        "download": "ডাউনলোড",
        "download_android": "অ্যান্ড্রয়েডের জন্য ডাউনলোড",
        "play": "Google Play থেকে নিন",
        "see_checks": "কীভাবে মেলায় দেখুন",
        "not_out": "প্রথম পাবলিক বিল্ড এখনো বের হয়নি।",
        "version_line": "সংস্করণ {version}, {size}",
        "h1": "যে খাতা ব্যাংকের সঙ্গে নিজেই মিলিয়ে দেখে",
        "lead": "যাঁদের পেমেন্টের খবর এসএমএসে আসে, তাঁদের সবার জন্য। বেঙ্গল লেজার আপনার ফোনে থাকা পেমেন্ট এসএমএস পড়ে, প্রতিটি অ্যাকাউন্টে কত আছে বের করে, আর যে টাকার কথা কোনো মেসেজে নেই তা দেখিয়ে দেয়। বাংলাদেশে পরীক্ষিত। ভারত, কেনিয়া, নাইজেরিয়া ও দক্ষিণ আফ্রিকায় পড়ে, তবে আগে জিজ্ঞেস করে। পাকিস্তান ও ফিলিপাইন শিখছে।",
        "facts": [
            ("চলে", "পুরোপুরি আপনার ফোনে"),
            ("ইন্টারনেট অনুমতি", "নেই"),
            ("ভাষা", '<span lang="en">English</span>, বাংলা'),
            ("লাগে", "অ্যান্ড্রয়েড ৭ বা নতুন"),
            ("কোড", "GitHub-এ প্রকাশ্য"),
        ],
        "alt": {
            "home": "হোম পাতা: মোট আছে ৮৩,৭৬১.৮০ টাকা, ডিসেম্বর জুড়ে তার রেখা, চারটি অ্যাকাউন্ট, আর তিনটি মেসেজ যা একবার দেখা দরকার।",
            "cash-flow-dark": "ডার্ক থিমে নগদ প্রবাহের হিসাব: ডিসেম্বরের শুরুর ব্যালেন্স থেকে শেষ ব্যালেন্স, ধাপে ধাপে।",
            "cash-flow": "নগদ প্রবাহের হিসাব: শুরুর ব্যালেন্স, এসেছে, খরচ, সঞ্চয়, ধার, ৩২০.০০ হিসাব মেলেনি আর শেষ ব্যালেন্স, প্রতিটির পাশে গত মাস।",
            "spending": "খরচের হিসাব: ২২ ডিসেম্বর পর্যন্ত খরচ ৩৩,৮৭৮.৭০, নভেম্বরের পাশে, আর প্রতিটি খাত তার দলে।",
            "trend": "ধারার হিসাব: ছয় মাসের আয়ের পাশে খরচ, আর প্রতি মাসে কত রইল।",
        },
        "checks_h2": "যে যোগ-বিয়োগ ব্যাংক আপনার ওপর ছেড়ে দেয়, তা এটি করে দেয়",
        "checks_p": "বেশির ভাগ পেমেন্ট এসএমএসের শেষে ব্যালেন্স থাকে। বেঙ্গল লেজার প্রতিটি মেসেজ ধরে সেটি লেখাগুলোর হিসাবের সঙ্গে মিলিয়ে দেখে।",
        "table_caption": "বিকাশের চারটি মেসেজ, প্রতিটির পর ব্যালেন্স কত হওয়ার কথা, আর বিকাশ কত ছেপেছে",
        "th": ["তারিখ", "বিকাশের মেসেজ", "লেখা", "বদল", "হওয়ার কথা", "বিকাশ বলছে", "যাচাই"],
        "month_short": "ডিসে",
        "matches": "মিলেছে",
        "gap_text": "১৯ থেকে ২১ ডিসেম্বরের মধ্যে বিকাশ থেকে বেরিয়ে গেছে, অথচ কোনো মেসেজে তার কারণ নেই। খাতা জিজ্ঞেস করে এটি কী ছিল, আর আপনি উত্তর না দেওয়া পর্যন্ত একে খরচের বাইরে রাখে।",
        "own_h2": "নিজের টাকা সরানো খরচ নয়",
        "own_p": "ব্যাংক থেকে ওয়ালেট, ক্যাশ আউট আর এটিএম, সবই ডেবিট এসএমএস পাঠায়। সব যোগ করলে খরচ দ্বিগুণ দেখাতে পারে। খাতা দুই দিক মিলিয়ে শুধু চার্জটুকু গোনে।",
        "own_sum": "ডিসেম্বরে এই অ্যাকাউন্টগুলো থেকে {total} বেরিয়েছে। তার {spent} খরচ।",
        "own_label": "ডিসেম্বরের প্রতিটি ডেবিট মেসেজ, কোনটি কী ছিল",
        "split": ["খরচ", "নিজের অ্যাকাউন্টের মধ্যে সরানো", "সঞ্চয়", "ধার দিয়েছি"],
        "reports_h2": "প্রতি মাসে পুরো হিসাব",
        "reports_p": "শুরুর ব্যালেন্স থেকে শেষ ব্যালেন্স, পাশে গত মাস। কোনো অঙ্কে ট্যাপ করলে তার পেছনের লেখাগুলো, আর লেখায় ট্যাপ করলে তার আসল মেসেজ।",
        "reports_label": "তিনটি হিসাব",
        "reports": [
            ("cash-flow", "নগদ প্রবাহ", "কী এল, কোথায় গেল, আর কত রইল।"),
            ("spending", "খরচ", "নির্দিষ্ট খরচ, রোজকার খরচ, আর গত মাস থেকে বদল।"),
            ("trend", "ধারা", "ছয় মাস, এক বছর, অথবা আপনার মেসেজে যত দিন আছে।"),
        ],
        "inside_h2": "আরও যা আছে",
        "inside_left": [
            ("সামনে আছে", "আগের পেমেন্ট থেকে পাওয়া ভাড়া ও বিল, আপনার যোগ করা পার্সেল, আর এসবের পর মোটামুটি কত থাকবে।"),
            ("মানুষ ও পাওনা-দেনা", "কে আপনাকে দেবে, আপনি কাকে দেবেন, আর কত দিন ধরে।"),
            ("চার্জ", "ক্যাশ আউট ও সেন্ড মানির প্রতিটি ফি, মাস ও বছর ধরে যোগ করা।"),
            ("খোঁজা", "“pathao ৩০০-এর বেশি” লিখুন, পেমেন্টগুলো আর তাদের মোট পেয়ে যাবেন।"),
            ("এসএমএস অনুমতি ছাড়া", "এসএমএস পড়তে দিতে না চাইলে মেসেজ শেয়ার করুন, পেস্ট করুন, অথবা বিবরণী ফাইল আনুন।"),
            ("নতুন মেসেজ", "অচেনা মেসেজে টাকার অঙ্ক, ব্যালেন্স ও নাম একবার দেখিয়ে দিন। পরেরটি অ্যাপ নিজেই পড়বে।"),
        ],
        "inside_right": [
            ("বিবরণী", "এক মাস, যেকোনো সময়সীমা, অথবা জুলাই থেকে জুনের জন্য পিডিএফ বা স্প্রেডশিট।"),
            ("হাতের টাকা", "হাতে কত আছে একবার বলে দিন। এটিএম ও ক্যাশ আউট এতে যোগ হয়।"),
            ("ব্যাকআপ", "একটি ফাইল, আপনার পাসফ্রেজে তালা দেওয়া, আপনি যেখানে চান সেখানে রাখা।"),
            ("বাংলা", "পুরো অ্যাপ, বাংলা সংখ্যা ও তারিখসহ।"),
            ("অ্যাপ যা করতে পারে", "অ্যাপটি কী কী করার অনুমতি পেয়েছে তা দেখানোর একটি পাতা, অ্যান্ড্রয়েড থেকেই পড়া।"),
        ],
        "privacy_h2": "এটি অনলাইনে যেতেই পারে না",
        "privacy_p": "কোনো অ্যাপ ইন্টারনেট ব্যবহার করতে পারে কেবল সেই অনুমতি চাইলে। বেঙ্গল লেজার তা চায় না। তাই আপনি নিজে না পাঠালে এটি যা পড়ে তার কিছুই আপনার ফোন ছেড়ে যেতে পারে না।",
        "check_h3": "নিজেই যাচাই করুন",
        "check_p": "বেঙ্গল লেজারের অ্যাপ ইনফো খুলুন, তারপর অনুমতি, তিন ফোঁটা, আর সব অনুমতি। তালিকায় নেটওয়ার্ক ব্যবহারের কথা নেই। ফোনভেদে নামগুলো একটু আলাদা। অ্যাপ নিজেও একই তালিকা দেখায়, সেটিংসে “এই অ্যাপ যা করতে পারে” পাতায়। কোডও GitHub-এ আছে, যে কেউ পড়ে দেখতে পারেন এটি কী করে।",
        "happens": [
            ("পেমেন্ট এসএমএস", "পড়া হয়, আর আসল মেসেজ পাশে রেখে আপনার খাতায় লেখা হয়।"),
            ("কোড ও অফার", "বাদ পড়ে। কখনো রাখা হয় না।"),
            ("ব্যক্তিগত মেসেজ", "ফোনেই দেখে বাদ দেওয়া হয়। কখনো রাখা হয় না।"),
            ("অচেনা ব্যাংক", "কখনো আন্দাজ করা হয় না। আগে আপনাকে জিজ্ঞেস করা হয়।"),
            ("বিজ্ঞাপন ও অ্যাকাউন্ট", "কোনোটিই নেই।"),
        ],
        "reads_h2": "প্রথম দিন থেকেই যেসব মেসেজ চেনে",
        "reads_p": "অন্য যেকোনো ব্যাংকের বেলায় অ্যাপ আপনাকে প্রথম মেসেজটি দেখায়, জিজ্ঞেস করে এটি কার অ্যাকাউন্ট, আর আপনার উত্তর মনে রাখে।",
        "reads_tested": "বাংলাদেশ, পরীক্ষিত",
        "reads_proving": "পড়ে, তবে আগে জিজ্ঞেস করে",
        "reads_learning": "শিখছে",
        "independent": "বেঙ্গল লেজার স্বাধীন। এখানে নাম থাকা কোনো ব্যাংক বা ওয়ালেট এটি বানায়নি, তাদের সঙ্গে এর কোনো সম্পর্কও নেই।",
        "install_h2": "নিজ হাতে ইনস্টল, তিন ধাপে",
        "steps": [
            ("ফাইল নামিয়ে খুলুন", "ব্রাউজার জিজ্ঞেস করবে এটি অ্যাপ ইনস্টল করতে পারবে কি না। এই একটির জন্য অনুমতি দিন।"),
            ("এসএমএস অনুমতি দিন", "অ্যান্ড্রয়েড আটকে দিলে অ্যাপ ইনফো খুলুন, তিন ফোঁটায় ট্যাপ করুন, তারপর সীমিত সেটিংসের অনুমতি দিন।"),
            ("হাতে কত আছে বলুন", "এই একটি কথাই কোনো মেসেজ জানে না। আপনার খাতা তৈরি।"),
        ],
        "install_note": "ফাইলটি আসে GitHub-এর রিলিজ পাতা থেকে। সংস্করণ ১ ব্যবহার করছেন? তার ওপরেই ইনস্টল করুন। আপনার খাতা চলে আসবে, আর পুরোনোটির একটি কপি থেকে যাবে।",
        "install_note_play": "ফাইলটি আসে GitHub-এর রিলিজ পাতা থেকে, Play Store থেকে নয়। সংস্করণ ১ ব্যবহার করছেন? তার ওপরেই ইনস্টল করুন। আপনার খাতা চলে আসবে, আর পুরোনোটির একটি কপি থেকে যাবে।",
        "play_protect": "ফোন ইনস্টল করতে না দিলে বুঝবেন, Play Store-এর বাইরের যে অ্যাপ এসএমএস পড়তে চায় তাকে Google Play Protect আটকাচ্ছে। Play Store-এর সংস্করণটি নিন।",
        "foot": 'বেঙ্গল লেজার, <a href="{author}">tanziro.com</a>-এর একটি টুল।',
        "foot_code": '<a href="{repo}">কোড GitHub-এ</a>।',
        "foot_note": "এই পাতার সব অঙ্ক একটি বানানো মাসের।",
        "other_lang": ("index.html", "en", "English"),
    },
}

# The mark is the app's icon: a block of 28 by 26 with three bars. Each bar is
# (x, y, width) and is 3 high.
MARK_BARS = ((4, 5, 20), (4, 11.5, 15), (4, 18, 22))

MARK = (
    '<svg class="mark" viewBox="0 0 28 26" aria-hidden="true" focusable="false">'
    '<rect class="mark-back" width="28" height="26"/>'
    + "".join(
        f'<rect class="mark-line" x="{x}" y="{y}" width="{w}" height="3"/>'
        for x, y, w in MARK_BARS
    )
    + "</svg>"
)


def build_icons() -> None:
    """The favicon. handover/07 draws none, so it is the mark in a square.

    favicon.svg turns to ink on canvas the other way round when the browser
    is dark, as the mark on the page does. The two PNG files are for browsers
    and home screens that take no SVG.
    """
    tokens = json.loads((ROOT / "handover" / "data" / "tokens.json").read_text(encoding="utf-8"))
    ink, canvas = tokens["colour"]["ink"], tokens["colour"]["canvas"]

    bars = "".join(
        f'<rect class="l" x="{x}" y="{y + 1}" width="{w}" height="3"/>' for x, y, w in MARK_BARS
    )
    svg = (
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 28 28">'
        f'<style>.b{{fill:{ink["light"]}}}.l{{fill:{canvas["light"]}}}'
        f'@media (prefers-color-scheme:dark){{.b{{fill:{ink["dark"]}}}.l{{fill:{canvas["dark"]}}}}}'
        "</style>"
        '<rect class="b" y="1" width="28" height="26"/>'
        f"{bars}</svg>\n"
    )
    (DOCS / "favicon.svg").write_text(svg, encoding="utf-8", newline="\n")

    def draw(size: int, mark_width: float, back=None) -> Image.Image:
        """The mark, mark_width wide, in the middle of a square of size."""
        big = 8  # drawn large and scaled down, so that the edges are smooth
        side = size * big
        unit = mark_width * big / 28
        left = (side - 28 * unit) / 2
        top = (side - 26 * unit) / 2
        im = Image.new("RGBA", (side, side), back or (0, 0, 0, 0))
        pen = ImageDraw.Draw(im)
        pen.rectangle(
            [left, top, left + 28 * unit - 1, top + 26 * unit - 1], fill=ink["light"]
        )
        for x, y, w in MARK_BARS:
            pen.rectangle(
                [left + x * unit, top + y * unit, left + (x + w) * unit - 1, top + (y + 3) * unit - 1],
                fill=canvas["light"],
            )
        return im.resize((size, size), Image.LANCZOS)

    draw(48, 48).save(DOCS / "favicon.png", format="PNG", optimize=True)
    # A home screen shows no see-through corners, so this one has the canvas
    # behind it and the mark at the size it has in the app's icon.
    draw(180, 108, canvas["light"]).convert("RGB").save(
        DOCS / "apple-touch-icon.png", format="PNG", optimize=True
    )


def _check(label: str) -> str:
    return (
        f'<svg class="tick" viewBox="0 0 18 18" role="img" aria-label="{label}" focusable="false">'
        '<path d="M15 4.5L6.75 12.75L3 9" fill="none" stroke="currentColor" stroke-width="1.75" '
        'stroke-linecap="round" stroke-linejoin="round"/></svg>'
    )


def render_page(lang: str) -> str:
    w = WORDS[lang]
    is_bn = lang == "bn"

    def fig(text: str) -> str:
        """Figures in the digits of the page's language."""
        return text.translate(_BN_DIGITS) if is_bn else text

    def money(minor: int, sign: bool = False) -> str:
        text = lakh(minor)
        if sign:
            text = ("+" if minor > 0 else "\u2212") + text
        return fig(text)

    # Download. While RELEASED is false the buttons are left out and the page
    # says that the first public build is not out yet.
    nav_button = hero_buttons = install_button = version_line = ""
    not_out = f'<p class="not-out">{w["not_out"]}</p>'
    see = f'<a class="btn btn-quiet" href="#checks">{w["see_checks"]}</a>'
    if RELEASED:
        nav_button = f'<a class="btn btn-primary" href="{APK_URL}">{w["download"]}</a>'
        apk = f'<a class="btn btn-primary" href="{APK_URL}">{w["download_android"]}</a>'
        install_button = apk
        if PLAY_URL:
            play = f'<a class="btn btn-primary" href="{PLAY_URL}">{w["play"]}</a>'
            apk_quiet = f'<a class="btn btn-quiet" href="{APK_URL}">{w["download_android"]}</a>'
            hero_buttons = f"{play}\n          {apk_quiet}\n          {see}"
            install_button = f"{play}\n          {apk_quiet}"
        else:
            hero_buttons = f"{apk}\n          {see}"
        line = w["version_line"].format(version=fig(VERSION), size=fig(APK_SIZE))
        version_line = f'\n          <p class="small version">{line}</p>'
    else:
        hero_buttons = f"{see}\n          {not_out}"
        install_button = not_out

    install_note = w["install_note_play"] if PLAY_URL else w["install_note"]
    play_protect = f'\n        <p class="small">{w["play_protect"]}</p>' if (RELEASED and PLAY_URL) else ""

    other_href, other_code, other_name = w["other_lang"]
    anchors = ["#checks", "#reports", "#privacy", "#install"]
    nav_links = "\n".join(
        f'          <a href="{href}">{label}</a>' for href, label in zip(anchors, w["nav"])
    )

    facts = "\n".join(
        "            <div><dt>{}</dt><dd>{}</dd></div>".format(
            label,
            f'<a href="{REPO_URL}">{value}</a>' if i == 4 else value,
        )
        for i, (label, value) in enumerate(w["facts"])
    )

    def phone(name: str, extra: str = "") -> str:
        cls = "phone" + (f" {extra}" if extra else "")
        return f'<img class="{cls}" src="img/{name}.webp" width="412" height="892" alt="{w["alt"][name]}">'

    # The table of checked messages.
    th = w["th"]
    head_cells = "\n".join(
        [
            f'              <th scope="col" role="columnheader">{th[0]}</th>',
            f'              <th scope="col" role="columnheader">{th[1]}</th>',
            f'              <th scope="col" role="columnheader">{th[2]}</th>',
            f'              <th scope="col" role="columnheader" class="num">{th[3]}</th>',
            f'              <th scope="col" role="columnheader" class="num">{th[4]}</th>',
            f'              <th scope="col" role="columnheader" class="num">{th[5]}</th>',
            f'              <th scope="col" role="columnheader" class="c-check"><span class="vh">{th[6]}</span></th>',
        ]
    )
    rows = []
    for i, m in enumerate(MESSAGES):
        off = m["should"] != m["says"]
        cls = " ".join(c for c in ("first" if i == 0 else "", "off" if off else "") if c)
        row_class = f' class="{cls}"' if cls else ""
        msg = m["msg"].replace("<kw>", '<span class="kw">').replace("</kw>", "</span>")
        check = (
            f'<span class="gap-figure">{money(m["should"] - m["says"])}</span>'
            if off
            else _check(w["matches"])
        )
        rows.append(
            f"""            <tr role="row"{row_class}>
              <td role="cell" class="c-date">{fig(str(m["day"]))} {w["month_short"]}</td>
              <td role="cell" class="c-msg" lang="en">{msg}</td>
              <td role="cell" class="c-entry"><span class="wide">{m["entry"][lang]}</span> <span class="narrow">{m["title"][lang]}</span></td>
              <td role="cell" class="num c-change" data-label="{th[3]}">{money(m["change"], sign=True)}</td>
              <td role="cell" class="num c-should" data-label="{th[4]}">{money(m["should"])}</td>
              <td role="cell" class="num c-says" data-label="{th[5]}">{money(m["says"])}</td>
              <td role="cell" class="c-check">{check}</td>
            </tr>"""
        )
    table_rows = "\n".join(rows)
    gap_minor = next(m["should"] - m["says"] for m in MESSAGES if m["should"] != m["says"])

    # The bar of debit messages, from the fixture.
    split = debit_split()
    kinds = ["spent", "moved", "saved", "lent"]
    segments = "\n".join(
        f"""          <li class="seg seg-{kinds[i]}" style="--share:{split["share"][i]};--rel:{split["rel"][i]}">
            <span class="seg-bar"></span>
            <span class="seg-value">{money(split["parts"][i])}</span>
            <span class="seg-label">{w["split"][i]}</span>
          </li>"""
        for i in range(4)
    )
    own_sum = w["own_sum"].format(total=money(split["total"]), spent=money(split["parts"][0]))

    screens = "\n".join(
        f"""          <figure class="screen">
            {phone(name)}
            <figcaption>
              <h3>{title}</h3>
              <p>{line}</p>
            </figcaption>
          </figure>"""
        for name, title, line in w["reports"]
    )

    def rules(items, indent: str) -> str:
        return "\n".join(
            f'{indent}<div class="rule"><dt>{label}</dt><dd>{text}</dd></div>' for label, text in items
        )

    # What it reads, country by country, from the markets fixture.
    all_markets = markets()
    by_trust = {"tested": [], "proving": [], "learning": []}
    for market in all_markets:
        by_trust[market["trust"]].append(market)
    tested_names = {p["name"] for market in by_trust["tested"] for p in market["providers"]}
    assert tested_names == set(BD_SENDERS), "the eight senders are not the fixture's"

    def country(name: str) -> str:
        return COUNTRY_BN[name] if is_bn else name

    senders = "\n".join(
        f"            <li>{BD_SENDERS_BN[name] if is_bn else name}</li>" for name in BD_SENDERS
    )
    joiner = ", "
    proving = rules(
        [
            (country(market["country"]), f'<span lang="en">{joiner.join(p["name"] for p in market["providers"])}</span>')
            for market in by_trust["proving"]
        ],
        "            ",
    )
    learning = "\n".join(f'            <li>{country(market["country"])}</li>' for market in by_trust["learning"])

    steps = "\n".join(
        f"""          <li>
            <span class="num">{fig(str(i + 1))}</span>
            <h3>{title}</h3>
            <p>{text}</p>
          </li>"""
        for i, (title, text) in enumerate(w["steps"])
    )

    foot = w["foot"].format(author=AUTHOR_URL)
    foot_code = w["foot_code"].format(repo=REPO_URL)

    return f"""<!DOCTYPE html>
<html lang="{lang}">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <meta name="color-scheme" content="light dark">
  <title>{w["title"]}</title>
  <meta name="description" content="{w["description"]}">
  <link rel="icon" href="favicon.png" type="image/png" sizes="48x48">
  <link rel="icon" href="favicon.svg" type="image/svg+xml">
  <link rel="apple-touch-icon" href="apple-touch-icon.png">
  <link rel="stylesheet" href="style.css">
</head>
<body id="top">
  <header class="nav">
    <div class="wrap nav-row">
      <a class="brand" href="#top">{MARK}<span>{w["name"]}</span></a>
      <nav class="nav-links" aria-label="{w["nav_label"]}">
{nav_links}
      </nav>
      <a class="lang" href="{other_href}" lang="{other_code}" hreflang="{other_code}">{other_name}</a>
      {nav_button}
    </div>
  </header>

  <main>
    <section class="hero">
      <div class="wrap">
        <h1>{w["h1"]}</h1>
        <div class="hero-body">
          <p class="lead hero-lead">{w["lead"]}</p>
          <div class="cta">
          {hero_buttons}{version_line}
          </div>
          <div class="product">
            {phone("home")}
            {phone("cash-flow-dark", "phone-dark")}
          </div>
          <dl class="facts">
{facts}
          </dl>
        </div>
      </div>
    </section>

    <section id="checks">
      <div class="wrap">
        <div class="head">
          <h2>{w["checks_h2"]}</h2>
          <p>{w["checks_p"]}</p>
        </div>
        <table class="checks" role="table">
          <caption class="vh">{w["table_caption"]}</caption>
          <thead role="rowgroup">
            <tr role="row">
{head_cells}
            </tr>
          </thead>
          <tbody role="rowgroup">
{table_rows}
          </tbody>
        </table>
        <p class="gap"><strong class="gap-amount">{money(gap_minor)}</strong> <span>{w["gap_text"]}</span></p>
      </div>
    </section>

    <section>
      <div class="wrap">
        <div class="head">
          <h2>{w["own_h2"]}</h2>
          <p>{w["own_p"]}</p>
        </div>
        <p class="sum">{own_sum}</p>
        <ul class="split" aria-label="{w["own_label"]}">
{segments}
        </ul>
      </div>
    </section>

    <section id="reports">
      <div class="wrap">
        <div class="head head-reports">
          <h2>{w["reports_h2"]}</h2>
          <p>{w["reports_p"]}</p>
        </div>
        <div class="screens" role="group" aria-label="{w["reports_label"]}" tabindex="0">
{screens}
        </div>
      </div>
    </section>

    <section class="inside">
      <div class="wrap">
        <h2>{w["inside_h2"]}</h2>
        <div class="cols">
          <dl class="rules">
{rules(w["inside_left"], "            ")}
          </dl>
          <dl class="rules">
{rules(w["inside_right"], "            ")}
          </dl>
        </div>
      </div>
    </section>

    <section id="privacy" class="band">
      <div class="wrap pair">
        <div class="pair-words">
          <h2>{w["privacy_h2"]}</h2>
          <p class="lead">{w["privacy_p"]}</p>
          <h3 class="strong">{w["check_h3"]}</h3>
          <p>{w["check_p"]}</p>
        </div>
        <dl class="rules">
{rules(w["happens"], "          ")}
        </dl>
      </div>
    </section>

    <section>
      <div class="wrap">
        <div class="pair">
          <div class="pair-words">
            <h2>{w["reads_h2"]}</h2>
            <p class="lead">{w["reads_p"]}</p>
          </div>
          <div class="reads">
            <h3 class="label">{w["reads_tested"]}</h3>
            <ul class="senders senders-four">
{senders}
            </ul>
            <h3 class="label">{w["reads_proving"]}</h3>
            <dl class="rules">
{proving}
            </dl>
            <h3 class="label">{w["reads_learning"]}</h3>
            <ul class="senders">
{learning}
            </ul>
          </div>
        </div>
        <p class="small independent">{w["independent"]}</p>
      </div>
    </section>

    <section id="install" class="install">
      <div class="wrap">
        <div class="head head-install">
          <h2>{w["install_h2"]}</h2>
          <div class="install-get">
          {install_button}
          </div>
        </div>
        <ol class="steps">
{steps}
        </ol>
        <p class="small install-note">{install_note}</p>{play_protect}
      </div>
    </section>
  </main>

  <footer class="foot">
    <div class="wrap foot-row">
      <p class="foot-main">{MARK}<span>{foot}</span></p>
      <p class="foot-code">{foot_code}</p>
      <p class="foot-note">{w["foot_note"]}</p>
    </div>
  </footer>
</body>
</html>
"""


def main() -> None:
    build_fonts()
    build_images()
    build_icons()
    (DOCS / "index.html").write_text(render_page("en"), encoding="utf-8")
    (DOCS / "bn.html").write_text(render_page("bn"), encoding="utf-8")
    print(f"Built docs/ (VERSION={VERSION}, RELEASED={RELEASED}, PLAY_URL={PLAY_URL!r})")


if __name__ == "__main__":
    main()
