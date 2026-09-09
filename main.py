#!/usr/bin/env python3
import sys
from pathlib import Path

from PyQt6.QtGui import QCursor, QGuiApplication
from PyQt6.QtQml import QQmlApplicationEngine
from PyQt6.QtCore import QUrl, QObject, pyqtSlot, pyqtSignal

# Allow running from source tree
BASE_DIR = Path(__file__).parent
QML_DIR = BASE_DIR / "qml"

class FileHelper(QObject):
    fileLoaded = pyqtSignal(str, str)  # path, content
    error = pyqtSignal(str)

    @pyqtSlot(result=int)
    def cursorX(self) -> int:
        return QCursor.pos().x()

    @pyqtSlot(result=int)
    def cursorY(self) -> int:
        return QCursor.pos().y()

    @staticmethod
    def _local_path(url_str: str) -> Path:
        if url_str.startswith("file://"):
            return Path(QUrl(url_str).toLocalFile())
        return Path(url_str)

    def _read_text(self, url_str: str) -> tuple[Path, str]:
        path = self._local_path(url_str)
        if not path.is_file():
            raise FileNotFoundError(f"File not found: {path}")
        return path, path.read_text(encoding="utf-8", errors="replace")

    @pyqtSlot(str)
    def loadFile(self, url_str: str) -> None:
        try:
            path, text = self._read_text(url_str)
            self.fileLoaded.emit(str(path), text)
        except Exception as e:
            self.error.emit(str(e))

    @pyqtSlot(str, result=str)
    def readFile(self, url_str: str) -> str:
        try:
            _, text = self._read_text(url_str)
            return text
        except Exception as e:
            self.error.emit(str(e))
            return ""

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

    initial_file = Path(sys.argv[1]).expanduser() if len(sys.argv) > 1 else None
    initial_text = ""
    initial_name = "Built-in demo"
    if initial_file is not None:
        initial_file = initial_file.resolve()
        if not initial_file.is_file():
            print(f"Could not load prompt: File not found: {initial_file}", file=sys.stderr)
            return 1
        try:
            initial_text = initial_file.read_text(encoding="utf-8", errors="replace")
            initial_name = initial_file.name
        except OSError as e:
            print(f"Could not load prompt: {e}", file=sys.stderr)
            return 1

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
    engine.rootContext().setContextProperty("InitialPromptText", initial_text)
    engine.rootContext().setContextProperty("InitialPromptName", initial_name)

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

    if initial_file is not None:
        print(f"Loaded prompt: {initial_file}", file=sys.stderr)

    ret = app.exec()
    return ret

if __name__ == "__main__":
    sys.exit(main())
