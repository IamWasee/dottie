#!/usr/bin/env python3
"""Prints why the app crashed while hosting the unit tests.

One crash fails every test that was running, with no reason in xcodebuild's
output, so the reason and the crashing thread's code are read from the crash
reports macOS writes.
"""

import glob
import json
import os
import time

REPORT_PATTERN = os.path.expanduser("~/Library/Logs/DiagnosticReports/**/Dottie*.ips")
SECONDS_TO_WAIT_FOR_A_REPORT = 20
MOST_FRAMES_PRINTED = 40


def report_paths():
    return sorted(glob.glob(REPORT_PATTERN, recursive=True), key=os.path.getmtime)


def print_report(report_path):
    with open(report_path, encoding="utf-8", errors="replace") as report_file:
        # The first line is a header; the rest is the report itself.
        report_file.readline()
        report = json.loads(report_file.read())
    print(f"== {os.path.basename(report_path)}")
    print("Reason:", json.dumps(report.get("exception")), json.dumps(report.get("termination")))
    print("Messages:", json.dumps(report.get("asi")))
    images = report.get("usedImages", [])
    threads = report.get("threads", [])
    crashed_threads = [thread for thread in threads if thread.get("triggered")]
    for frame in (crashed_threads[0]["frames"] if crashed_threads else [])[:MOST_FRAMES_PRINTED]:
        image_index = frame.get("imageIndex", -1)
        image_name = images[image_index].get("name", "?") if 0 <= image_index < len(images) else "?"
        place = f" ({frame['sourceFile']}:{frame.get('sourceLine', '?')})" if "sourceFile" in frame else ""
        print(f"  {image_name}  {frame.get('symbol', '?')}{place}")


def main():
    deadline = time.time() + SECONDS_TO_WAIT_FOR_A_REPORT
    while not report_paths() and time.time() < deadline:
        time.sleep(2)
    paths = report_paths()
    if not paths:
        print("No crash report: the tests failed on their own.")
    for report_path in paths[-3:]:
        try:
            print_report(report_path)
        except (OSError, ValueError, KeyError) as problem:
            print(f"Couldn't read {report_path}: {problem}")


if __name__ == "__main__":
    main()
