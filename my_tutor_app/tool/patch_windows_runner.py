"""Batch 2 (11.1): changes to the generated Windows runner (windows/runner/), run by prepare_windows.sh.
- One Dars only: opening Dars again shows the window that is already running (also when it waits in the tray).
- Started by Windows at sign-in ("Dars.exe --tray"): no window, Dars waits in the tray.
Run from my_tutor_app/ after `flutter create`."""
import re
import sys

MAIN = "windows/runner/main.cpp"
WIN = "windows/runner/flutter_window.cpp"

ONE_DARS = r'''
  // Batch 2: one Dars only. A second start shows the running Dars instead (unless Windows started it at
  // sign-in, then it just ends).
  ::CreateMutexW(nullptr, TRUE, L"Local\\DarsSingleInstance");
  if (::GetLastError() == ERROR_ALREADY_EXISTS) {
    if (!wcsstr(::GetCommandLineW(), L"--tray")) {
      HWND running = ::FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", L"Dars");
      if (running) {
        ::ShowWindow(running, SW_SHOW);
        if (::IsIconic(running)) ::ShowWindow(running, SW_RESTORE);
        ::SetForegroundWindow(running);
      }
    }
    return EXIT_SUCCESS;
  }
'''

def patch_main():
    s = open(MAIN, encoding="utf-8").read()
    if "DarsSingleInstance" in s:
        return
    m = re.search(r"wWinMain\([^)]*\)\s*\{", s)
    if not m:
        sys.exit("wWinMain not found in " + MAIN)
    s = s[: m.end()] + ONE_DARS + s[m.end():]
    s = "#include <cwchar>\n" + s
    open(MAIN, "w", encoding="utf-8").write(s)

def patch_window():
    s = open(WIN, encoding="utf-8").read()
    if "--tray" in s:
        return
    old = "this->Show();"
    if s.count(old) != 1:
        sys.exit("expected one 'this->Show();' in " + WIN)
    s = s.replace(old, 'if (!wcsstr(::GetCommandLineW(), L"--tray")) this->Show();  // Batch 2: started in the tray')
    s = "#include <cwchar>\n" + s
    open(WIN, "w", encoding="utf-8").write(s)

patch_main()
patch_window()
print("runner patched: one Dars, --tray starts hidden")
