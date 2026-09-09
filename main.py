#!/usr/bin/env python3
import sys
from pathlib import Path

from PyQt6.QtGui import QGuiApplication
from PyQt6.QtQml import QQmlApplicationEngine
from PyQt6.QtCore import QUrl, QObject, pyqtSlot, pyqtSignal

# Allow running from source tree
BASE_DIR = Path(__file__).parent
QML_DIR = BASE_DIR / "qml"

class FileHelper(QObject):
    fileLoaded = pyqtSignal(str, str)  # path, content
    error = pyqtSignal(str)

    @pyqtSlot(str)
    def loadFile(self, url_str: str) -> None:
        # url_str may be file:// or qrc
        try:
            # Handle file:// urls from FileDialog
            if url_str.startswith("file://"):
                path = QUrl(url_str).toLocalFile()
            else:
                path = url_str
            p = Path(path)
            if not p.is_file():
                self.error.emit(f"File not found: {path}")
                return
            text = p.read_text(encoding="utf-8", errors="replace")
            self.fileLoaded.emit(str(p), text)
        except Exception as e:
            self.error.emit(str(e))

    @pyqtSlot(str, str)
    def saveFile(self, url_str: str, content: str) -> None:
        try:
            if url_str.startswith("file://"):
                path = QUrl(url_str).toLocalFile()
            else:
                path = url_str
            Path(path).write_text(content, encoding="utf-8")
        except Exception as e:
            self.error.emit(str(e))


def main() -> int:
    # Workaround for KDE: ensure layer-shell plugin is found
    # Qt will use wayland by default on wayland session
    # Force Qt to use wayland if available (not xcb)
    # Let Qt select the current display platform automatically.

    app = QGuiApplication(sys.argv)
    app.setApplicationName("Prompter")
    app.setApplicationDisplayName("Wayland Prompter")
    app.setOrganizationName("prompter")

    engine = QQmlApplicationEngine()

    def on_warnings(warnings):
        for w in warnings:
            print("QML Warning:", w.toString(), file=sys.stderr)
    engine.warnings.connect(on_warnings)

    # Expose helper
    helper = FileHelper()
    engine.rootContext().setContextProperty("FileHelper", helper)
    engine.rootContext().setContextProperty("AppBaseDir", str(BASE_DIR))

    # Add import path just in case
    engine.addImportPath(str(QML_DIR))
    # Ensure system qml import path includes kde layershell
    # (already in /usr/lib/qt6/qml by default)

    qml_file = QML_DIR / "Main.qml"
    if not qml_file.exists():
        print(f"QML not found: {qml_file}", file=sys.stderr)
        return 1

    engine.load(QUrl.fromLocalFile(str(qml_file)))

    if not engine.rootObjects():
        print("Failed to load QML", file=sys.stderr)
        return 1

    ret = app.exec()
    return ret

if __name__ == "__main__":
    sys.exit(main())
