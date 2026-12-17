"""Build a SideStore source.json for a versioned GitHub Release of ChronoChime."""
import argparse
import datetime
import json
import plistlib
import re
from pathlib import Path
from urllib.parse import urlsplit
from zipfile import ZipFile


def make_source(ipa: Path, tag: str, release_root: str, release_date: str, notes: str) -> dict:
    parsed = urlsplit(release_root)
    if (
        parsed.scheme != "https"
        or not parsed.hostname
        or parsed.username
        or parsed.password
        or parsed.query
        or parsed.fragment
    ):
        raise ValueError("A credential-free HTTPS URL is required for the release directory.")
    datetime.datetime.fromisoformat(release_date.replace("Z", "+00:00"))

    with ZipFile(ipa) as archive:
        info = plistlib.loads(archive.read("Payload/ChronoChime.app/Info.plist"))
        executable = info["CFBundleExecutable"]
        if f"Payload/ChronoChime.app/{executable}" not in archive.namelist():
            raise ValueError("The IPA does not contain the app executable.")

    if info["CFBundleIdentifier"] != "com.chronochime.alarm":
        raise ValueError(f"Unexpected bundle identifier: {info['CFBundleIdentifier']}")

    version = info["CFBundleShortVersionString"]
    if not re.fullmatch(r"\d+\.\d+\.\d+", version) or tag != f"v{version}":
        raise ValueError(f"Release tag ({tag}) must match IPA version (v{version}).")

    root = release_root.rstrip("/")
    version_url = f"{root}/download/{tag}"
    item = {
        "version": version,
        "date": release_date,
        "localizedDescription": notes,
        "downloadURL": f"{version_url}/ChronoChime.ipa",
        "size": ipa.stat().st_size,
        "minOSVersion": info.get("MinimumOSVersion", "16.0"),
    }
    return {
        "name": "ChronoChime",
        "identifier": "com.chronochime.alarm.source",
        "sourceURL": f"{root}/latest/download/source.json",
        "apps": [
            {
                "name": "ChronoChime",
                "bundleIdentifier": info["CFBundleIdentifier"],
                "developerName": "koyuuuuu",
                "subtitle": "アナログ時計＆大量音源・LiveContainer対応目覚まし",
                "localizedDescription": (
                    "4テーマ切替のアナログ時計、内蔵42種＋ネット音源検索＋ライブラリ音楽、"
                    "1分単位スヌーズ＆回数制限・長押し/計算解除、ロック中・消音モード貫通鳴動に対応した"
                    "LiveContainer・SideStore向け目覚ましアプリです。"
                ),
                "iconURL": f"{version_url}/ChronoChime.png",
                "tintColor": "E8B860",
                "versions": [item],
            }
        ],
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ipa", type=Path)
    parser.add_argument("--tag", required=True)
    parser.add_argument("--release-root", required=True)
    parser.add_argument("--output", type=Path, default=Path("source.json"))
    parser.add_argument(
        "--date",
        default=datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"),
    )
    parser.add_argument(
        "--notes",
        default="v1.0.1: ロック・消音テスト時に無音になりバイブのみ鳴っていたバックグラウンドオーディオ切替バグを修正。さらにBluetooth・有線イヤホン接続中でもiPhone本体スピーカーから強制鳴動する機能を追加しました。",
    )
    args = parser.parse_args()
    try:
        source = make_source(args.ipa, args.tag, args.release_root, args.date, args.notes)
    except (ValueError, KeyError) as error:
        parser.error(str(error))
    args.output.write_text(json.dumps(source, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
