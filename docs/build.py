#!/usr/bin/env python3
"""Builds docs/index.html, docs/bn.html, subsetted WOFF2 fonts, and WebP screenshots.

No external network requests are ever generated into docs/.
Set RELEASED = True only once the signed GitHub release asset returns HTTP 200.
Set PLAY_URL only once the Google Play listing is live.
"""

from pathlib import Path
import shutil
from PIL import Image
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
PART_TWO = True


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
    mapping = {
        "home.webp": "04_home.png",
        "cash-flow-dark.webp": "23_cash_flow_dark.png",
        "cash-flow.webp": "14_cash_flow.png",
        "spending.webp": "20_spending.png",
        "trend.webp": "21_trend.png",
    }
    for out_name, golden_name in mapping.items():
        src = ROOT / "test" / "goldens" / golden_name
        dst = IMG_OUT / out_name
        with Image.open(src) as im:
            im.save(dst, format="WEBP", quality=86, method=6)


def render_page(lang: str) -> str:
    is_bn = lang == "bn"
    other_href = "index.html" if is_bn else "bn.html"
    other_label = "English" if is_bn else "বাংলা"

    if RELEASED:
        download_nav = f'<a class="btn btn-primary" href="{APK_URL}">{"ডাউনলোড" if is_bn else "Download"}</a>'
        if PLAY_URL:
            hero_cta = (
                f'<a class="btn btn-primary" href="{PLAY_URL}">{"Google Play থেকে নিন" if is_bn else "Get it on Google Play"}</a>'
                f'<a class="btn btn-quiet" href="{APK_URL}">{"APK ডাউনলোড (" + VERSION + ", " + APK_SIZE + ")" if is_bn else f"Download APK ({VERSION}, {APK_SIZE})"}</a>'
            )
        else:
            hero_cta = (
                f'<a class="btn btn-primary" href="{APK_URL}">{"APK ডাউনলোড (" + VERSION + ", " + APK_SIZE + ")" if is_bn else f"Download APK ({VERSION}, {APK_SIZE})"}</a>'
                f'<a class="btn btn-quiet" href="{REPO_URL}">{"GitHub-এ কোড দেখুন" if is_bn else "Public on GitHub"}</a>'
            )
    else:
        download_nav = ""
        not_out = (
            "প্রথম পাবলিক বিল্ড এখনো প্রকাশিত হয়নি।"
            if is_bn
            else "The first public build is not out yet."
        )
        hero_cta = (
            f'<div class="release-note">{not_out}</div>'
            f'<a class="btn btn-quiet" href="{REPO_URL}">{"GitHub-এ কোড" if is_bn else "Public on GitHub"}</a>'
        )

    play_protect_note = ""
    if PLAY_URL:
        play_protect_note = (
            '<p class="subtle">ফোন ইনস্টল আটকালে বুঝবেন Play Store-এর বাইরের SMS-পড়া অ্যাপে Google Play Protect বাধা দিচ্ছে। Play Store সংস্করণ ব্যবহার করুন।</p>'
            if is_bn
            else '<p class="subtle">If your phone refuses to install it, Google Play Protect is stopping an app from outside the Play Store that asks to read SMS. Use the Play Store version.</p>'
        )

    if not is_bn:
        hero_lead = (
            "A ledger for anyone whose payments are confirmed by SMS, built from the messages already on your phone. It is tested in Bangladesh, reads and asks first in India, Kenya, Nigeria and South Africa, and is learning Pakistan and the Philippines. Nothing leaves your phone."
            if PART_TWO
            else "A ledger built from the payment SMS already on your phone. It reads bank and mobile wallet alerts, checks every printed balance, and never asks for internet access."
        )
        extra_features = (
            """
            <div class="ruled-item"><h3>Other ways in</h3><p class="muted">Share a message from your SMS app, paste one directly, or bring in a CSV statement without granting SMS access.</p></div>
            <div class="ruled-item"><h3>Teach a new message</h3><p class="muted">Tap the amount, balance, party and reference in any unknown bank alert once so the app reads future alerts like it.</p></div>
            <div class="ruled-item"><h3>What this app can do</h3><p class="muted">A screen in Settings reads Android's own permission list and build signature live every time you open it.</p></div>
            """
            if PART_TWO
            else ""
        )
        privacy_extra = (
            '<li><strong>See permissions inside the app:</strong> open Settings &rarr; "What this app can do" to see Android\'s live permission list and signing fingerprint.</li>'
            if PART_TWO
            else ""
        )
        senders_block = (
            """
            <p class="muted"><strong>Bangladesh (tested):</strong></p>
            <div class="senders-list">
              <span class="sender-pill">bKash</span><span class="sender-pill">Nagad</span><span class="sender-pill">Pathao Pay</span><span class="sender-pill">DBBL</span><span class="sender-pill">EBL</span><span class="sender-pill">City Bank and AMEX</span><span class="sender-pill">Al-Arafah</span><span class="sender-pill">Midland</span>
            </div>
            <p class="muted" style="margin-top:20px;"><strong>Reads, and asks first (proving):</strong></p>
            <div class="senders-list">
              <span class="sender-pill">India: HDFC Bank, State Bank of India, Axis Bank</span>
              <span class="sender-pill">Kenya: M-PESA, Airtel Money, KCB, Equity Bank, Co-operative Bank</span>
              <span class="sender-pill">Nigeria: GTBank, Zenith Bank, Moniepoint, OPay</span>
              <span class="sender-pill">South Africa: FNB, Absa, Capitec</span>
            </div>
            <p class="muted" style="margin-top:20px;"><strong>Learning:</strong></p>
            <div class="senders-list">
              <span class="sender-pill">Pakistan (PKR)</span><span class="sender-pill">Philippines (PHP)</span>
            </div>
            """
            if PART_TWO
            else """
            <div class="senders-list">
              <span class="sender-pill">bKash</span><span class="sender-pill">Nagad</span><span class="sender-pill">Pathao Pay</span><span class="sender-pill">DBBL</span><span class="sender-pill">EBL</span><span class="sender-pill">City Bank and AMEX</span><span class="sender-pill">Al-Arafah</span><span class="sender-pill">Midland</span>
            </div>
            """
        )

        return f"""<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>Bengal Ledger — Offline SMS ledger for Android</title>
  <link rel="stylesheet" href="style.css">
</head>
<body>
  <header class="bar">
    <div class="wrap bar-inner">
      <a class="brand" href="index.html">
        <span class="mark" aria-hidden="true"><span></span><span></span><span></span></span>
        <span>Bengal Ledger</span>
      </a>
      <nav class="nav-links" aria-label="Primary">
        <a href="#checks">How it checks</a>
        <a href="#reports">Reports</a>
        <a href="#privacy">Privacy</a>
        <a href="#install">Install</a>
      </nav>
      <div class="bar-actions">
        <a class="btn btn-quiet" href="{other_href}">{other_label}</a>
        {download_nav}
      </div>
    </div>
  </header>

  <main>
    <section>
      <div class="wrap hero-grid">
        <div>
          <h1>Your payment SMS, reconciled into one ledger.</h1>
          <p class="lead">{hero_lead}</p>
          <div class="hero-actions">{hero_cta}</div>
          <ul class="facts">
            <li><span>Internet permission</span><strong>None</strong></li>
            <li><span>Android version</span><strong>Android 7 or newer</strong></li>
            <li><span>Languages</span><strong>English and Bangla</strong></li>
            <li><span>Export</span><strong>PDF or spreadsheet (CSV)</strong></li>
            <li><span>Version</span><strong>{VERSION}</strong></li>
          </ul>
        </div>
        <div class="hero-phones">
          <img class="phone-frame" src="img/home.webp" width="412" height="892" alt="Bengal Ledger Home screen showing total balance, accounts and monthly summary in light theme">
          <img class="phone-frame" src="img/cash-flow-dark.webp" width="412" height="892" alt="Bengal Ledger Cash flow report in dark theme showing bridge chart and reconciled statement">
        </div>
      </div>
    </section>

    <section id="checks">
      <div class="wrap">
        <h2>A printed balance is the truth.</h2>
        <p class="lead">Instead of guessing totals from income minus spending, Bengal Ledger checks every printed balance against the messages before it and flags what does not add up.</p>
        <div class="table-wrap">
          <table class="ledger-table">
            <thead>
              <tr>
                <th>Message (bKash)</th>
                <th class="num">Should leave</th>
                <th class="num">bKash printed</th>
                <th class="num">Check</th>
              </tr>
            </thead>
            <tbody>
              <tr>
                <td><span class="kw">Deposit</span> from iBanking <span class="kw">Tk 6,000.00</span> · Balance <span class="kw">Tk 8,950.00</span></td>
                <td class="num">8,950.00</td>
                <td class="num">8,950.00</td>
                <td class="num in-text">Matches</td>
              </tr>
              <tr>
                <td><span class="kw">Bill paid</span> Link3 <span class="kw">Tk 1,050.00</span> · Balance <span class="kw">Tk 7,900.00</span></td>
                <td class="num">7,900.00</td>
                <td class="num">7,900.00</td>
                <td class="num in-text">Matches</td>
              </tr>
              <tr>
                <td><span class="kw">Payment</span> SHWAPNO <span class="kw">Tk 2,717.70</span> · Balance <span class="kw">Tk 5,182.30</span></td>
                <td class="num">5,182.30</td>
                <td class="num">5,182.30</td>
                <td class="num in-text">Matches</td>
              </tr>
              <tr class="gap-row">
                <td><span class="kw">Payment</span> PATHAO <span class="kw">Tk 460.00</span> · Balance <span class="kw">Tk 4,402.30</span></td>
                <td class="num">5,182.30</td>
                <td class="num alert-text">4,862.30 before payment</td>
                <td class="num alert-text">&minus;320.00 gap</td>
              </tr>
            </tbody>
          </table>
        </div>
        <p class="muted" style="margin-top:16px;">When a gap opens, the app asks whether you spent it, moved it, have the missing SMS to paste, or want to leave it marked as not explained.</p>
      </div>
    </section>

    <section>
      <div class="wrap">
        <h2>Moving your own money is not spending.</h2>
        <p class="lead">In our sample December month, debit SMS totalled ৳ 62,196.00 — but less than half was actual spending.</p>
        <div class="bar-card">
          <div class="subtle">Total debit alerts in December: ৳ 62,196.00</div>
          <div class="stacked-bar" role="img" aria-label="Debit alerts split into Spent 30,696, Moved 24,000, Saved 5,000, Lent 2,500">
            <div class="seg-spent" style="width:49.35%"></div>
            <div class="seg-moved" style="width:38.59%"></div>
            <div class="seg-saved" style="width:8.04%"></div>
            <div class="seg-lent" style="width:4.02%"></div>
          </div>
          <div class="bar-legend">
            <div class="legend-item">
              <div class="subtle"><span class="legend-dot seg-spent"></span>Spent</div>
              <strong>৳ 30,696.00</strong>
            </div>
            <div class="legend-item">
              <div class="subtle"><span class="legend-dot seg-moved"></span>Moved between own accounts</div>
              <strong>৳ 24,000.00</strong>
            </div>
            <div class="legend-item">
              <div class="subtle"><span class="legend-dot seg-saved"></span>Saved (DPS)</div>
              <strong>৳ 5,000.00</strong>
            </div>
            <div class="legend-item">
              <div class="subtle"><span class="legend-dot seg-lent"></span>Lent</div>
              <strong>৳ 2,500.00</strong>
            </div>
          </div>
        </div>
      </div>
    </section>

    <section id="reports">
      <div class="wrap">
        <h2>Reports that close to the paisa.</h2>
        <div class="reports-grid">
          <div class="report-card">
            <h3>Cash flow</h3>
            <p class="muted">Opening balance, inflows, spending, savings, unexplained gaps, and closing balance — both columns close.</p>
            <img class="phone-frame" src="img/cash-flow.webp" width="412" height="892" alt="Cash flow statement screen showing opening balance, bridge chart, and closing balance">
          </div>
          <div class="report-card">
            <h3>Spending</h3>
            <p class="muted">Compare daily cumulative spending against the same days last month across Fixed, Everyday, and Other.</p>
            <img class="phone-frame" src="img/spending.webp" width="412" height="892" alt="Spending report screen showing cumulative line comparison and three category groups">
          </div>
          <div class="report-card">
            <h3>Trend</h3>
            <p class="muted">See monthly income beside spending over six months and your average left over from complete months.</p>
            <img class="phone-frame" src="img/trend.webp" width="412" height="892" alt="Trend report screen showing six-month paired bars and monthly table">
          </div>
        </div>
      </div>
    </section>

    <section>
      <div class="wrap">
        <h2>Also inside</h2>
        <div class="two-col">
          <div class="ruled-item"><h3>Review queue</h3><p class="muted">Ambiguous messages wait for one tap instead of guessing wrong, with rules you can inspect or delete.</p></div>
          <div class="ruled-item"><h3>People and dues</h3><p class="muted">Track loans given, repayments, and shop tabs separately from everyday spending.</p></div>
          <div class="ruled-item"><h3>Coming up</h3><p class="muted">Detects repeating bills, savings, and expected parcels to estimate what stays after the next 30 days.</p></div>
          <div class="ruled-item"><h3>Plain-phrase search</h3><p class="muted">Search like "pathao over 300", "in november", "cash", or "moved" with totals and monthly bars.</p></div>
          <div class="ruled-item"><h3>PDF or spreadsheet</h3><p class="muted">Export A4 Bangla-shaped PDFs via Android native rendering or formula-safe UTF-8 CSV files.</p></div>
          <div class="ruled-item"><h3>Encrypted backup</h3><p class="muted">Argon2id + AES-256-GCM .bledger files on your phone with atomic restore.</p></div>
          <div class="ruled-item"><h3>App lock and privacy</h3><p class="muted">Biometric or device PIN lock plus FLAG_SECURE when locked or hiding amounts.</p></div>
          <div class="ruled-item"><h3>Full Bangla and dark mode</h3><p class="muted">Every label, digit, date, and number grouping switches cleanly with bundled fonts.</p></div>
          {extra_features}
        </div>
      </div>
    </section>

    <section id="privacy" class="privacy-band">
      <div class="wrap">
        <h2>Nothing leaves your phone.</h2>
        <p class="lead">The release APK does not declare the Android internet permission. Even if a bug tried to send data, Android would block it.</p>
        <div class="two-col">
          <div class="ruled-item">
            <h3>What happens to each SMS</h3>
            <p class="muted">Payment messages are stored in your local SQLite database. Verification codes (OTPs), promotional offers, and personal messages are skipped in memory and never saved.</p>
          </div>
          <div class="ruled-item">
            <h3>Check it yourself</h3>
            <p class="muted">Open Android Settings &rarr; Apps &rarr; Bengal Ledger &rarr; Permissions (wording differs by phone maker). You will see SMS and no network permission.</p>
            <ul class="muted" style="padding-left:18px; margin-top:8px;">
              <li>Android cloud backup and device transfer are disabled in the manifest.</li>
              {privacy_extra}
            </ul>
          </div>
        </div>
      </div>
    </section>

    <section>
      <div class="wrap">
        <h2>Messages it reads</h2>
        <p class="muted">Built-in layouts for the senders below, plus a general reader for a message it has not seen before.</p>
        {senders_block}
      </div>
    </section>

    <section id="install">
      <div class="wrap">
        <h2>Install</h2>
        <div class="steps-grid">
          <div class="step-card">
            <h3>1. Get the app</h3>
            <p class="muted">Download the signed Android APK once published (Android 7 / API 24 or newer).</p>
          </div>
          <div class="step-card">
            <h3>2. Allow SMS access</h3>
            <p class="muted">On Android 13+, sideloaded apps need "Allow restricted settings" in App Info before turning on SMS.</p>
          </div>
          <div class="step-card">
            <h3>3. Keep your history</h3>
            <p class="muted">Version 1 ledgers move across automatically in one backup-first transaction when signed with the same key.</p>
          </div>
        </div>
        {play_protect_note}
      </div>
    </section>
  </main>

  <footer class="site-footer">
    <div class="wrap footer-row">
      <div><strong>Bengal Ledger</strong> · <a href="{AUTHOR_URL}">tanziro.com</a> · <a href="{REPO_URL}">Code on GitHub</a></div>
      <div>All names, balances and sample messages shown on this page are made up.</div>
    </div>
  </footer>
</body>
</html>
"""
    else:
        hero_lead_bn = (
            "যাঁদের পেমেন্টের প্রমাণ এসএমএস-এ আসে, তাঁদের জন্য ফোনে থাকা মেসেজ থেকেই তৈরি হিসাবের খাতা। বাংলাদেশে পরীক্ষিত; ভারত, কেনিয়া, নাইজেরিয়া ও দক্ষিণ আফ্রিকায় পড়ে এবং আগে জিজ্ঞেস করে; পাকিস্তান ও ফিলিপাইন শিখছে। কিছুই ফোনের বাইরে যায় না।"
            if PART_TWO
            else "আপনার ফোনে থাকা পেমেন্ট এসএমএস থেকেই তৈরি হিসাবের খাতা। ব্যাংক ও মোবাইল ওয়ালেটের মেসেজ পড়ে, প্রতিটি ব্যালেন্স মিলিয়ে দেখে, এবং কখনো ইন্টারনেট অনুমতি চায় না।"
        )
        senders_bn = (
            """
            <p class="muted"><strong>বাংলাদেশ (পরীক্ষিত):</strong></p>
            <div class="senders-list">
              <span class="sender-pill">bKash</span><span class="sender-pill">Nagad</span><span class="sender-pill">Pathao Pay</span><span class="sender-pill">DBBL</span><span class="sender-pill">EBL</span><span class="sender-pill">City Bank and AMEX</span><span class="sender-pill">Al-Arafah</span><span class="sender-pill">Midland</span>
            </div>
            <p class="muted" style="margin-top:20px;"><strong>পড়ে, এবং আগে জিজ্ঞেস করে:</strong></p>
            <div class="senders-list">
              <span class="sender-pill">ভারত: HDFC Bank, State Bank of India, Axis Bank</span>
              <span class="sender-pill">কেনিয়া: M-PESA, Airtel Money, KCB, Equity Bank, Co-operative Bank</span>
              <span class="sender-pill">নাইজেরিয়া: GTBank, Zenith Bank, Moniepoint, OPay</span>
              <span class="sender-pill">দক্ষিণ আফ্রিকা: FNB, Absa, Capitec</span>
            </div>
            <p class="muted" style="margin-top:20px;"><strong>শিখছে:</strong></p>
            <div class="senders-list">
              <span class="sender-pill">পাকিস্তান (PKR)</span><span class="sender-pill">ফিলিপাইন (PHP)</span>
            </div>
            """
            if PART_TWO
            else """
            <div class="senders-list">
              <span class="sender-pill">bKash</span><span class="sender-pill">Nagad</span><span class="sender-pill">Pathao Pay</span><span class="sender-pill">DBBL</span><span class="sender-pill">EBL</span><span class="sender-pill">City Bank and AMEX</span><span class="sender-pill">Al-Arafah</span><span class="sender-pill">Midland</span>
            </div>
            """
        )

        return f"""<!DOCTYPE html>
<html lang="bn">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>বেঙ্গল লেজার — অফলাইন এসএমএস হিসাবের খাতা</title>
  <link rel="stylesheet" href="style.css">
</head>
<body>
  <header class="bar">
    <div class="wrap bar-inner">
      <a class="brand" href="bn.html">
        <span class="mark" aria-hidden="true"><span></span><span></span><span></span></span>
        <span>বেঙ্গল লেজার</span>
      </a>
      <nav class="nav-links" aria-label="প্রধান মেনু">
        <a href="#checks">মিল যাচাই</a>
        <a href="#reports">রিপোর্ট</a>
        <a href="#privacy">গোপনীয়তা</a>
        <a href="#install">ইনস্টল</a>
      </nav>
      <div class="bar-actions">
        <a class="btn btn-quiet" href="{other_href}">{other_label}</a>
        {download_nav}
      </div>
    </div>
  </header>

  <main>
    <section>
      <div class="wrap hero-grid">
        <div>
          <h1>আপনার পেমেন্ট এসএমএস থেকে এক খাতায় নিখুঁত হিসাব।</h1>
          <p class="lead">{hero_lead_bn}</p>
          <div class="hero-actions">{hero_cta}</div>
          <ul class="facts">
            <li><span>ইন্টারনেট অনুমতি</span><strong>নেই</strong></li>
            <li><span>অ্যান্ড্রয়েড সংস্করণ</span><strong>অ্যান্ড্রয়েড ৭ বা নতুন</strong></li>
            <li><span>ভাষা</span><strong>বাংলা ও ইংরেজি</strong></li>
            <li><span>এক্সপোর্ট</span><strong>পিডিএফ বা স্প্রেডশিট (CSV)</strong></li>
            <li><span>সংস্করণ</span><strong>{VERSION}</strong></li>
          </ul>
        </div>
        <div class="hero-phones">
          <img class="phone-frame" src="img/home.webp" width="412" height="892" alt="বেঙ্গল লেজার হোম স্ক্রিন, মোট ব্যালেন্স ও হিসাবের তালিকা">
          <img class="phone-frame" src="img/cash-flow-dark.webp" width="412" height="892" alt="ডার্ক মোডে নগদ প্রবাহ রিপোর্ট">
        </div>
      </div>
    </section>

    <section id="checks">
      <div class="wrap">
        <h2>মেসেজের ব্যালেন্সই আসল সত্য।</h2>
        <p class="lead">শুধু আয় থেকে খরচ বাদ দিয়ে অনুমান না করে, বেঙ্গল লেজার প্রতিটি মেসেজের ব্যালেন্স মিলিয়ে দেখে এবং কোথাও না মিললে দেখিয়ে দেয়।</p>
        <div class="table-wrap">
          <table class="ledger-table">
            <thead>
              <tr>
                <th>মেসেজ (bKash)</th>
                <th class="num">থাকার কথা</th>
                <th class="num">bKash লিখেছে</th>
                <th class="num">যাচাই</th>
              </tr>
            </thead>
            <tbody>
              <tr>
                <td><span class="kw">Deposit</span> iBanking <span class="kw">Tk 6,000.00</span> · Balance <span class="kw">Tk 8,950.00</span></td>
                <td class="num">৮,৯৫০.০০</td>
                <td class="num">৮,৯৫০.০০</td>
                <td class="num in-text">মিলেছে</td>
              </tr>
              <tr>
                <td><span class="kw">Bill paid</span> Link3 <span class="kw">Tk 1,050.00</span> · Balance <span class="kw">Tk 7,900.00</span></td>
                <td class="num">৭,৯০০.০০</td>
                <td class="num">৭,৯০০.০০</td>
                <td class="num in-text">মিলেছে</td>
              </tr>
              <tr>
                <td><span class="kw">Payment</span> SHWAPNO <span class="kw">Tk 2,717.70</span> · Balance <span class="kw">Tk 5,182.30</span></td>
                <td class="num">৫,১৮২.৩০</td>
                <td class="num">৫,১৮২.৩০</td>
                <td class="num in-text">মিলেছে</td>
              </tr>
              <tr class="gap-row">
                <td><span class="kw">Payment</span> PATHAO <span class="kw">Tk 460.00</span> · Balance <span class="kw">Tk 4,402.30</span></td>
                <td class="num">৫,১৮২.৩০</td>
                <td class="num alert-text">৪,৮৬২.৩০ (পেমেন্টের আগে)</td>
                <td class="num alert-text">&minus;৩২০.০০ অমিল</td>
              </tr>
            </tbody>
          </table>
        </div>
      </div>
    </section>

    <section>
      <div class="wrap">
        <h2>নিজের হিসাবে টাকা সরানো খরচ নয়।</h2>
        <p class="lead">নমুনা ডিসেম্বর মাসে মোট ডেবিট মেসেজ ছিল ৳ ৬২,১৯৬.০০ — কিন্তু এর অর্ধেকেরও কম ছিল আসল খরচ।</p>
        <div class="bar-card">
          <div class="subtle">ডিসেম্বরের মোট ডেবিট মেসেজ: ৳ ৬২,১৯৬.০০</div>
          <div class="stacked-bar" role="img" aria-label="খরচ ৩০,৬৯৬, স্থানান্তর ২৪,০০০, সঞ্চয় ৫,০০০, ধার ২,৫০০">
            <div class="seg-spent" style="width:49.35%"></div>
            <div class="seg-moved" style="width:38.59%"></div>
            <div class="seg-saved" style="width:8.04%"></div>
            <div class="seg-lent" style="width:4.02%"></div>
          </div>
          <div class="bar-legend">
            <div class="legend-item"><div class="subtle"><span class="legend-dot seg-spent"></span>খরচ</div><strong>৳ ৩০,৬৯৬.০০</strong></div>
            <div class="legend-item"><div class="subtle"><span class="legend-dot seg-moved"></span>নিজের হিসাবে স্থানান্তর</div><strong>৳ ২৪,০০০.০০</strong></div>
            <div class="legend-item"><div class="subtle"><span class="legend-dot seg-saved"></span>সঞ্চয় (ডিপিএস)</div><strong>৳ ৫,০০০.০০</strong></div>
            <div class="legend-item"><div class="subtle"><span class="legend-dot seg-lent"></span>ধার</div><strong>৳ ২,৫০০.০০</strong></div>
          </div>
        </div>
      </div>
    </section>

    <section id="reports">
      <div class="wrap">
        <h2>প্রতিটি পয়সা মেলানো রিপোর্ট।</h2>
        <div class="reports-grid">
          <div class="report-card">
            <h3>নগদ প্রবাহ</h3>
            <p class="muted">শুরুর ব্যালেন্স, আয়, খরচ, সঞ্চয় ও শেষ ব্যালেন্স — প্রতিটি কলাম হুবহু মেলে।</p>
            <img class="phone-frame" src="img/cash-flow.webp" width="412" height="892" alt="নগদ প্রবাহ রিপোর্ট">
          </div>
          <div class="report-card">
            <h3>খরচ</h3>
            <p class="muted">গত মাসের একই দিন পর্যন্ত খরচের সাথে তুলনা করুন নির্দিষ্ট, দৈনন্দিন ও অন্যান্য খাতে।</p>
            <img class="phone-frame" src="img/spending.webp" width="412" height="892" alt="খরচের রিপোর্ট">
          </div>
          <div class="report-card">
            <h3>ধারা</h3>
            <p class="muted">ছয় মাসের আয় ও খরচের তুলনা এবং পূর্ণ মাসগুলোর গড় সঞ্চয় দেখুন।</p>
            <img class="phone-frame" src="img/trend.webp" width="412" height="892" alt="মাসিক ধারার রিপোর্ট">
          </div>
        </div>
      </div>
    </section>

    <section id="privacy" class="privacy-band">
      <div class="wrap">
        <h2>কোনো তথ্য ফোন থেকে বাইরে যায় না।</h2>
        <p class="lead">রিলিজ অ্যাপে অ্যান্ড্রয়েডের ইন্টারনেট অনুমতিই নেই। তাই কোনো তথ্য বাইরে পাঠানো সম্ভব নয়।</p>
        <div class="two-col">
          <div class="ruled-item">
            <h3>প্রতিটি মেসেজের কী হয়</h3>
            <p class="muted">শুধু পেমেন্ট মেসেজ আপনার ফোনের লোকাল ডেটাবেসে থাকে। কোড (OTP), অফার ও ব্যক্তিগত মেসেজ কখনো সংরক্ষণ হয় না।</p>
          </div>
          <div class="ruled-item">
            <h3>নিজেই যাচাই করুন</h3>
            <p class="muted">অ্যান্ড্রয়েড সেটিংস &rarr; অ্যাপস &rarr; বেঙ্গল লেজার &rarr; অনুমতি (ফোনভেদে নাম আলাদা হতে পারে) খুললেই দেখবেন কোনো নেটওয়ার্ক অনুমতি নেই।</p>
          </div>
        </div>
      </div>
    </section>

    <section>
      <div class="wrap">
        <h2>যেসব মেসেজ পড়ে</h2>
        {senders_bn}
      </div>
    </section>

    <section id="install">
      <div class="wrap">
        <h2>ইনস্টল</h2>
        <div class="steps-grid">
          <div class="step-card"><h3>১. অ্যাপ নামান</h3><p class="muted">প্রকাশিত হলে স্বাক্ষরিত APK নামান (অ্যান্ড্রয়েড ৭ বা নতুন)।</p></div>
          <div class="step-card"><h3>২. এসএমএস অনুমতি দিন</h3><p class="muted">অ্যান্ড্রয়েড ১৩+ ফোনে অ্যাপ ইনফো থেকে সীমিত সেটিংস চালু করে এসএমএস দিন।</p></div>
          <div class="step-card"><h3>৩. পুরোনো হিসাব আনুন</h3><p class="muted">একই কী দিয়ে স্বাক্ষরিত হলে সংস্করণ ১-এর হিসাব স্বয়ংক্রিয়ভাবে চলে আসে।</p></div>
        </div>
        {play_protect_note}
      </div>
    </section>
  </main>

  <footer class="site-footer">
    <div class="wrap footer-row">
      <div><strong>বেঙ্গল লেজার</strong> · <a href="{AUTHOR_URL}">tanziro.com</a> · <a href="{REPO_URL}">GitHub-এ কোড</a></div>
      <div>এই পাতায় দেখানো সব নাম, ব্যালেন্স ও নমুনা মেসেজ কাল্পনিক।</div>
    </div>
  </footer>
</body>
</html>
"""


def main() -> None:
    build_fonts()
    build_images()
    (DOCS / "index.html").write_text(render_page("en"), encoding="utf-8")
    (DOCS / "bn.html").write_text(render_page("bn"), encoding="utf-8")
    print(f"Built docs/ (VERSION={VERSION}, RELEASED={RELEASED}, PLAY_URL={PLAY_URL!r})")


if __name__ == "__main__":
    main()
