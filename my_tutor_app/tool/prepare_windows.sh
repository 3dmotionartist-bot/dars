#!/usr/bin/env bash
# Round W: generates the Windows platform folder and gives the desktop app Dars' name and icon.
# Used by .github/workflows/windows.yml on a Windows build server (Git Bash). Run from my_tutor_app/.
set -euo pipefail
cd "$(dirname "$0")/.."

flutter config --enable-windows-desktop
flutter create --org com.dars --project-name my_tutor_app --platforms=windows .

# The program file is Dars.exe and the window is called "Dars" (not "my_tutor_app").
sed -i 's/set(BINARY_NAME "my_tutor_app")/set(BINARY_NAME "Dars")/' windows/CMakeLists.txt
sed -i 's/L"my_tutor_app"/L"Dars"/' windows/runner/main.cpp
# A window that fits a laptop screen, with room for the chat list.
sed -i 's/Win32Window::Size size(1280, 720);/Win32Window::Size size(1100, 760);/' windows/runner/main.cpp
R=windows/runner/Runner.rc
sed -i 's/"CompanyName", "com.dars"/"CompanyName", "Dars"/; s/"FileDescription", "my_tutor_app"/"FileDescription", "Dars"/' "$R"
sed -i 's/"InternalName", "my_tutor_app"/"InternalName", "Dars"/; s/"OriginalFilename", "my_tutor_app.exe"/"OriginalFilename", "Dars.exe"/' "$R"
sed -i 's/"ProductName", "my_tutor_app"/"ProductName", "Dars"/' "$R"
grep -n 'BINARY_NAME "' windows/CMakeLists.txt
grep -n 'L"Dars"' windows/runner/main.cpp

# Batch 2 (11.1): one Dars only, and "Dars.exe --tray" (Windows sign-in) starts hidden in the tray.
python tool/patch_windows_runner.py
grep -n 'DarsSingleInstance' windows/runner/main.cpp
grep -n -- '--tray' windows/runner/flutter_window.cpp

# The Dars icon (same picture as the website's favicon).
python -m pip install --quiet pillow
python tool/make_windows_icon.py windows/runner/resources/app_icon.ico

# Batch 2 (11.1): the tray icons (assets/tray/), the same picture with a red dot for unread.
python tool/make_tray_icons.py
