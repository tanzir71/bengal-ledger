#!/usr/bin/env bash
set -euo pipefail

AFTER_PUSH=0
for arg in "$@"; do
  if [[ "$arg" == "--after-push" || "$arg" == "-AfterPush" ]]; then
    AFTER_PUSH=1
  fi
done

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

echo "=== Bengal Ledger Gate ==="

echo "[1/7] flutter analyze --no-fatal-infos"
flutter analyze --no-fatal-infos

echo "[2/7] flutter test"
MAX_TESTS=0
if [[ -f "handover/PROGRESS.md" ]]; then
  while IFS= read -r line; do
    if [[ "$line" == \|* ]]; then
      cell="$(echo "$line" | awk -F'|' '{print $5}' | tr -d '[:space:]')"
      if [[ "$cell" =~ ^[0-9]+$ ]] && (( cell > MAX_TESTS )); then
        MAX_TESTS="$cell"
      fi
    fi
  done < "handover/PROGRESS.md"
fi

TEST_LOG="$(mktemp)"
trap 'rm -f "$TEST_LOG"' EXIT
flutter test --reporter expanded | tee "$TEST_LOG"
PASSED_TESTS="$(grep -E '\+[0-9]+( -[0-9]+)?: All tests passed!' "$TEST_LOG" | tail -n 1 | sed -E 's/.*\+([0-9]+).*/\1/' || true)"
if [[ -z "$PASSED_TESTS" || "$PASSED_TESTS" -le 0 ]]; then
  echo "Step 2 failed: could not parse passed test count" >&2
  exit 1
fi
if (( PASSED_TESTS < MAX_TESTS )); then
  echo "Step 2 failed: passed tests ($PASSED_TESTS) < highest recorded in PROGRESS.md ($MAX_TESTS)" >&2
  exit 1
fi
echo "Tests passed: $PASSED_TESTS (minimum from PROGRESS.md: $MAX_TESTS)"

SDK_DIR="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Android/Sdk}}"
BUILD_TOOLS_DIR=""
if [[ -d "$SDK_DIR/build-tools" ]]; then
  BUILD_TOOLS_DIR="$(find "$SDK_DIR/build-tools" -mindepth 1 -maxdepth 1 -type d | sort -V | tail -n 1)"
fi

APK_PATH="build/app/outputs/flutter-apk/app-release.apk"
BUILD_SUMMARY="not run"
ZIPALIGN_SUMMARY="not run"
PERM_SUMMARY="not run"

if [[ -z "$BUILD_TOOLS_DIR" ]]; then
  echo "[3/7] flutter build apk --release: not run (no Android toolchain)"
  echo "[4/7] aapt dump permissions: not run (no Android toolchain)"
  echo "[5/7] zipalign: not run (no Android toolchain)"
else
  echo "[3/7] flutter build apk --release"
  flutter build apk --release
  test -f "$APK_PATH"
  BUILD_SUMMARY="ok"

  echo "[4/7] aapt dump permissions"
  AAPT_OUT="$("$BUILD_TOOLS_DIR/aapt" dump permissions "$APK_PATH")"
  PERMS=()
  while IFS= read -r line; do
    if [[ "$line" =~ ^uses-permission(-sdk-23)?:\ name=\'([^\']+)\' ]]; then
      PERMS+=("${BASH_REMATCH[2]}")
    elif [[ "$line" =~ ^permission:\ ([^[:space:]]+)$ ]]; then
      PERMS+=("${BASH_REMATCH[1]}")
    fi
  done <<< "$AAPT_OUT"

  if (( ${#PERMS[@]} == 0 )); then
    echo "Step 4 failed: no permissions parsed from aapt output" >&2
    exit 1
  fi

  UNIQ_PERMS="$(printf '%s\n' "${PERMS[@]}" | sort -u)"
  while IFS= read -r perm; do
    case "$perm" in
      android.permission.READ_SMS|android.permission.USE_BIOMETRIC|bengalledger.offline.sms.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION)
        ;;
      *)
        echo "Step 4 failed: unexpected APK permission: $perm" >&2
        exit 1
        ;;
    esac
  done <<< "$UNIQ_PERMS"
  PERM_SUMMARY="$(echo "$UNIQ_PERMS" | paste -sd ', ' -)"
  echo "APK permissions: $PERM_SUMMARY"

  echo "[5/7] zipalign -c -P 16 4"
  "$BUILD_TOOLS_DIR/zipalign" -c -P 16 4 "$APK_PATH"
  ZIPALIGN_SUMMARY="ok"
fi

echo "[6/7] fixture immutability (handover/data, test/baseline)"
for p in handover/data test/baseline; do
  FIRST_COMMIT="$(git log --diff-filter=A --reverse --format=%H -- "$p" | head -n 1 || true)"
  if [[ -n "$FIRST_COMMIT" ]]; then
    git diff --quiet "$FIRST_COMMIT" HEAD -- "$p"
    git diff --quiet HEAD -- "$p"
    if [[ -n "$(git status --porcelain -- "$p")" ]]; then
      echo "Step 6 failed: $p has working tree changes" >&2
      exit 1
    fi
  fi
done

AFTER_PUSH_SUMMARY="skipped (no --after-push)"
if (( AFTER_PUSH == 1 )); then
  echo "[7/7] git status and origin/main..HEAD"
  if [[ -n "$(git status --porcelain)" ]]; then
    echo "Step 7 failed: working tree is not clean" >&2
    exit 1
  fi
  if [[ -n "$(git rev-list origin/main..HEAD)" ]]; then
    echo "Step 7 failed: unpushed commits on HEAD" >&2
    exit 1
  fi
  AFTER_PUSH_SUMMARY="ok"
else
  echo "[7/7] post-push check skipped (pass --after-push to enforce)"
fi

echo "VERIFY PASS: analyze=ok; tests=$PASSED_TESTS (min=$MAX_TESTS); apk=$BUILD_SUMMARY; zipalign=$ZIPALIGN_SUMMARY; perms=[$PERM_SUMMARY]; fixtures=ok; afterPush=$AFTER_PUSH_SUMMARY"
