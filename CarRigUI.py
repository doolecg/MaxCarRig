"""V1 Simple Car Rig: the PySide panel for 3ds Max 2025 and later.

The rigs and every button's work stay in CarRig.ms. The SCR button opens that script's classic window off
screen and runs this file. The panel reads the tool's state as JSON (MaxCarRig_UI.pyState) a couple of times a
second and calls the same functions the classic buttons call (PART 9 of CarRig.ms), so both always agree.
"""
import glob
import json
import re
import os
import tempfile
import time

from pymxs import runtime as rt
import qtmax

try:
    from PySide6 import QtCore, QtGui, QtWidgets
except ImportError:
    from PySide2 import QtCore, QtGui, QtWidgets

Qt = QtCore.Qt

BG = "#2a2c31"
PANEL = "#33363c"
WELL = "#2b2d32"
FIELD = "#26282d"
BUTTON = "#3d4047"
BUTTON_HOVER = "#474a52"
TEXT = "#dcdee2"
MUTED = "#a3a7ae"
FAINT = "#7c8089"
ACCENT = "#c96f52"
ACCENT_HOVER = "#d47c60"
ON_ACCENT = "#1d1e21"
WARN = "#e8a25c"
PICKED = "#4b3a34"
# Section title bars, one muted tone per kind of job (setting up cars, ground, changing rigs, output, the rest).
# Each keeps the title text at 5:1 contrast or better.
TONES = {"setup": "#4c5366", "ground": "#6b5c3a", "edit": "#42594f", "output": "#6a463d", "other": "#3d4047"}
FOOTER = "#34373d"

UNIT_NAMES = {1: "km/h", 2: "mph", 3: "m/s"}
SHORT_UNITS = {"millimeters": "mm", "centimeters": "cm", "meters": "m", "kilometers": "km",
               "inches": "in", "feet": "ft", "miles": "mi"}
SLOT_LABELS = ["Body", "FL", "FR", "RL", "RR", "BOTTOM", "Path"]
SLOT_MIME = "application/x-v1carrig-slot"
DOCK_NAME = "V1CarRigDock"
SCALES = (80, 90, 100, 110, 125)
SCALE = 1.0


def px(n):
    """A size in pixels at the panel's scale (About > Size)."""
    return max(1, int(round(n * SCALE)))


def icon_pixmap(kind, colour=TEXT, size=36):
    pm = QtGui.QPixmap(size, size)
    pm.fill(Qt.transparent)
    p = QtGui.QPainter(pm)
    p.setRenderHint(QtGui.QPainter.Antialiasing)
    pen = QtGui.QPen(QtGui.QColor(colour), size / 13.0)
    pen.setCapStyle(Qt.RoundCap)
    pen.setJoinStyle(Qt.RoundJoin)
    p.setPen(pen)
    s = size / 36.0

    def line(x1, y1, x2, y2):
        p.drawLine(QtCore.QPointF(x1 * s, y1 * s), QtCore.QPointF(x2 * s, y2 * s))

    def poly(*pts):
        p.drawPolyline(QtGui.QPolygonF([QtCore.QPointF(x * s, y * s) for x, y in pts]))

    if kind == "plus":
        line(9, 18, 27, 18)
        line(18, 9, 18, 27)
    elif kind == "minus":
        line(9, 18, 27, 18)
    elif kind == "close":
        line(11, 11, 25, 25)
        line(25, 11, 11, 25)
    elif kind == "search":
        p.drawEllipse(QtCore.QRectF(8 * s, 8 * s, 15 * s, 15 * s))
        line(21, 21, 28, 28)
    elif kind == "target":
        p.drawEllipse(QtCore.QRectF(11 * s, 11 * s, 14 * s, 14 * s))
        line(18, 5, 18, 11)
        line(18, 25, 18, 31)
        line(5, 18, 11, 18)
        line(25, 18, 31, 18)
    elif kind == "trash":
        line(8, 11, 28, 11)
        poly((15, 11), (15, 7.5), (21, 7.5), (21, 11))
        poly((11, 11), (12.5, 29), (23.5, 29), (25, 11))
    elif kind == "down":
        poly((11, 14), (18, 21), (25, 14))
    elif kind == "right":
        poly((14, 11), (21, 18), (14, 25))
    elif kind == "tick":
        poly((9, 18.5), (15, 24.5), (27, 11.5))
    p.end()
    return pm


def icon(kind, colour=TEXT):
    return QtGui.QIcon(icon_pixmap(kind, colour))


def write_style_images():
    """Check box ticks and combo box arrows for the style sheet, which can only load them from files."""
    folder = os.path.join(tempfile.gettempdir(), "v1_carrig_ui")
    os.makedirs(folder, exist_ok=True)
    paths = {}
    for name, kind, colour in (("tick", "tick", ON_ACCENT), ("arrow", "down", MUTED)):
        path = os.path.join(folder, name + ".png")
        icon_pixmap(kind, colour, 32).save(path)
        paths[name] = path.replace("\\", "/")
    return paths


def style_sheet():
    img = write_style_images()
    return f"""
QWidget#v1root, QWidget#v1scroll {{ background: {BG}; color: {TEXT}; font-family: "Segoe UI"; font-size: {px(12)}px; }}
QWidget#v1root QWidget {{ color: {TEXT}; font-family: "Segoe UI"; font-size: {px(12)}px; }}
QFrame#section {{ background: {PANEL}; border-radius: {px(4)}px; }}
QFrame#footer {{ background: {FOOTER}; }}
QLabel#muted {{ color: {MUTED}; }}
QLabel#small {{ color: {MUTED}; font-size: {px(11)}px; }}
QLabel#sectionTitle {{ font-size: {px(13)}px; font-weight: 600; }}
QLabel#brand {{ font-family: Georgia; font-size: {px(16)}px; }}
QLabel#warn {{ color: {WARN}; }}
QPushButton {{ background: {BUTTON}; border: {px(1)}px solid transparent; border-radius: {px(4)}px; padding: {px(4)}px {px(10)}px; min-height: {px(18)}px; }}
QPushButton:hover {{ background: {BUTTON_HOVER}; }}
QPushButton:pressed {{ background: #34373d; }}
QPushButton:focus {{ border-color: {ACCENT}; }}
QPushButton:disabled {{ color: {FAINT}; background: #35383e; }}
QPushButton#primary {{ background: {ACCENT}; color: {ON_ACCENT}; font-weight: 600; min-height: {px(24)}px; }}
QPushButton#primary:hover {{ background: {ACCENT_HOVER}; }}
QPushButton#primary:focus {{ border-color: {TEXT}; }}
QPushButton#slot {{ background: transparent; text-align: left; padding: {px(2)}px {px(5)}px; min-height: {px(16)}px; }}
QPushButton#slot:hover {{ background: {BUTTON}; }}
QPushButton#slot:checked {{ background: {PICKED}; }}
QPushButton#swatch {{ border-radius: {px(4)}px; min-height: {px(20)}px; }}
QToolButton#iconbtn {{ background: transparent; border: {px(1)}px solid transparent; border-radius: {px(4)}px; padding: {px(3)}px; }}
QToolButton#iconbtn:hover {{ background: {BUTTON}; }}
QToolButton#iconbtn:focus {{ border-color: {ACCENT}; }}
QToolButton#chevron {{ background: transparent; border: none; padding: 0px; }}
QToolButton#titlebtn {{ background: transparent; border: none; font-size: {px(13)}px; font-weight: 600; padding: {px(2)}px 0px; }}
QToolButton#titlebtn:focus {{ color: {ACCENT}; }}
QFrame#seg {{ background: {FIELD}; border-radius: {px(5)}px; }}
QToolButton#segbtn {{ background: transparent; color: {MUTED}; border: {px(1)}px solid transparent; border-radius: {px(4)}px; padding: {px(3)}px {px(10)}px; }}
QToolButton#segbtn:hover {{ color: {TEXT}; }}
QToolButton#segbtn:checked {{ background: {BUTTON_HOVER}; color: {TEXT}; }}
QToolButton#segbtn:focus {{ border-color: {ACCENT}; }}
QToolButton#segbtn:disabled {{ color: {FAINT}; }}
QToolButton#chip {{ background: {FIELD}; border: {px(1)}px solid transparent; border-radius: {px(4)}px; padding: {px(3)}px {px(8)}px; }}
QToolButton#chip:hover {{ background: {BUTTON}; }}
QToolButton#chip:checked {{ background: {PICKED}; }}
QToolButton#chip:focus {{ border-color: {ACCENT}; }}
QSpinBox, QDoubleSpinBox, QComboBox, QLineEdit {{ background: {FIELD}; border: {px(1)}px solid transparent; border-radius: {px(4)}px; padding: {px(3)}px {px(6)}px; min-height: {px(16)}px; }}
QSpinBox:focus, QDoubleSpinBox:focus, QComboBox:focus, QLineEdit:focus {{ border-color: {ACCENT}; }}
QSpinBox:disabled, QDoubleSpinBox:disabled, QComboBox:disabled {{ color: {FAINT}; }}
QComboBox::drop-down {{ border: none; width: {px(22)}px; }}
QComboBox::down-arrow {{ image: url("{img['arrow']}"); width: {px(12)}px; height: {px(12)}px; }}
QComboBox QAbstractItemView {{ background: {FIELD}; color: {TEXT}; selection-background-color: {PICKED}; border: {px(1)}px solid {BUTTON}; }}
QCheckBox {{ spacing: {px(7)}px; }}
QCheckBox::indicator {{ width: {px(15)}px; height: {px(15)}px; border-radius: {px(3)}px; background: {FIELD}; border: {px(1)}px solid #60646c; }}
QCheckBox::indicator:checked {{ background: {ACCENT}; border-color: {ACCENT}; image: url("{img['tick']}"); }}
QCheckBox:focus {{ color: {ACCENT}; }}
QCheckBox:disabled {{ color: {FAINT}; }}
QTreeWidget {{ background: {WELL}; border: none; border-radius: {px(4)}px; outline: 0; }}
QTreeWidget::item {{ padding: {px(3)}px {px(4)}px; border: none; }}
QTreeWidget::item:selected {{ background: {PICKED}; color: {TEXT}; }}
QTreeWidget::item:hover {{ background: #33363c; }}
QListWidget {{ background: {WELL}; border: none; border-radius: {px(4)}px; outline: 0; }}
QListWidget::item {{ padding: {px(3)}px {px(4)}px; border: none; }}
QListWidget::item:hover {{ background: #33363c; }}
QListWidget::item:selected {{ background: {PICKED}; color: {TEXT}; }}
QListWidget::indicator {{ width: {px(15)}px; height: {px(15)}px; border-radius: {px(3)}px; background: {FIELD}; border: {px(1)}px solid #60646c; }}
QListWidget::indicator:checked {{ background: {ACCENT}; border-color: {ACCENT}; image: url("{img['tick']}"); }}
QHeaderView::section {{ background: {WELL}; color: {MUTED}; border: none; padding: {px(4)}px {px(4)}px; font-size: {px(11)}px; }}
QScrollArea {{ border: none; background: {BG}; }}
QScrollBar:vertical {{ background: transparent; width: {px(10)}px; margin: {px(2)}px; }}
QScrollBar::handle:vertical {{ background: #4a4d55; border-radius: {px(3)}px; min-height: {px(24)}px; }}
QScrollBar::add-line, QScrollBar::sub-line {{ height: 0px; width: 0px; }}
QScrollBar:horizontal {{ background: transparent; height: {px(10)}px; margin: {px(2)}px; }}
QScrollBar::handle:horizontal {{ background: #4a4d55; border-radius: {px(3)}px; min-width: {px(30)}px; }}
QToolTip {{ background: #1f2124; color: {TEXT}; border: {px(1)}px solid #44474e; padding: {px(6)}px; }}
QFrame#statusbar {{ background: {BG}; }}
"""


class MaxError(Exception):
    pass


class Bridge(object):
    """Talks to the hidden classic window (MaxCarRig_UI in CarRig.ms)."""

    def run(self, code):
        try:
            return rt.execute(code)
        except Exception as e:
            raise MaxError(str(e))

    def host_open(self):
        try:
            return bool(rt.execute("MaxCarRig_UI != undefined and MaxCarRig_UI.open"))
        except Exception:
            return False

    def ensure_host(self):
        if not self.host_open():
            self.run("MaxCarRig_openTool true")

    def state(self):
        return json.loads(self.run("MaxCarRig_UI.pyState()"))


class FlowLayout(QtWidgets.QLayout):
    """Lays its widgets out in rows that wrap, like words (the ground chips)."""

    def __init__(self, parent=None, spacing=6):
        super().__init__(parent)
        self._items = []
        self._spacing = spacing
        self.setContentsMargins(0, 0, 0, 0)

    def addItem(self, item):
        self._items.append(item)

    def count(self):
        return len(self._items)

    def itemAt(self, i):
        return self._items[i] if 0 <= i < len(self._items) else None

    def takeAt(self, i):
        return self._items.pop(i) if 0 <= i < len(self._items) else None

    def expandingDirections(self):
        return Qt.Orientation(0)

    def hasHeightForWidth(self):
        return True

    def heightForWidth(self, width):
        return self._place(QtCore.QRect(0, 0, width, 0), True)

    def setGeometry(self, rect):
        super().setGeometry(rect)
        self._place(rect, False)

    def sizeHint(self):
        return self.minimumSize()

    def minimumSize(self):
        size = QtCore.QSize()
        for item in self._items:
            size = size.expandedTo(item.minimumSize())
        return size

    def _place(self, rect, test):
        x, y, row = rect.x(), rect.y(), 0
        for item in self._items:
            hint = item.sizeHint()
            if x + hint.width() > rect.right() + 1 and row > 0:
                x = rect.x()
                y += row + self._spacing
                row = 0
            if not test:
                item.setGeometry(QtCore.QRect(QtCore.QPoint(x, y), hint))
            x += hint.width() + self._spacing
            row = max(row, hint.height())
        return y + row - rect.y()


class ChipList(QtWidgets.QWidget):
    """Object names as chips that wrap (ground lists). Click one to highlight it for the minus button."""

    def __init__(self, tip):
        super().__init__()
        self.flow = FlowLayout(self)
        self.group = QtWidgets.QButtonGroup(self)
        self.group.setExclusive(True)
        self.tip = tip
        self.names = []

    def set_names(self, names):
        if names == self.names:
            return
        picked = self.group.checkedButton()
        keep = picked.text() if picked is not None else None
        for b in self.group.buttons():
            self.group.removeButton(b)
        while self.flow.count():
            item = self.flow.takeAt(0)
            if item.widget() is not None:
                item.widget().deleteLater()
        for name in names:
            chip = QtWidgets.QToolButton()
            chip.setObjectName("chip")
            chip.setText(name)
            chip.setCheckable(True)
            chip.setToolTip(self.tip)
            chip.setChecked(name == keep)
            self.group.addButton(chip)
            self.flow.addWidget(chip)
        self.names = list(names)
        self.setVisible(bool(names))
        self.updateGeometry()

    def picked(self):
        """1-based position of the highlighted chip, or 0."""
        b = self.group.checkedButton()
        return self.group.buttons().index(b) + 1 if b is not None else 0


def icon_button(kind, tip, slot):
    b = QtWidgets.QToolButton()
    b.setObjectName("iconbtn")
    b.setIcon(icon(kind))
    b.setIconSize(QtCore.QSize(px(15), px(15)))
    b.setFixedSize(px(26), px(26))
    b.setToolTip(tip)
    b.setAccessibleName(tip.split(".")[0])
    b.setFocusPolicy(Qt.StrongFocus)
    b.clicked.connect(slot)
    return b


def button(text, tip, slot, primary=False):
    b = QtWidgets.QPushButton(text)
    if primary:
        b.setObjectName("primary")
    b.setToolTip(tip)
    b.clicked.connect(slot)
    return b


def label(text, name="muted"):
    lab = QtWidgets.QLabel(text)
    lab.setObjectName(name)
    return lab


class ClickLabel(QtWidgets.QLabel):
    clicked = QtCore.Signal()

    def mousePressEvent(self, e):
        self.clicked.emit()
        super().mousePressEvent(e)


def spin(lo, hi, decimals=0, suffix="", tip=""):
    s = QtWidgets.QDoubleSpinBox() if decimals else QtWidgets.QSpinBox()
    if decimals:
        s.setDecimals(decimals)
    s.setRange(lo, hi)
    s.setButtonSymbols(QtWidgets.QAbstractSpinBox.NoButtons)
    s.setKeyboardTracking(False)
    if suffix:
        s.setSuffix(" " + suffix)
    s.setToolTip(tip)
    return s


def checkbox(text, tip):
    c = QtWidgets.QCheckBox(text)
    c.setToolTip(tip)
    return c


class Segmented(QtWidgets.QFrame):
    """A row of options where one is on (Simple / Body / Per wheel). Values count from 1, as in MaxScript."""

    changed = QtCore.Signal(int)

    def __init__(self, labels, tips=None):
        super().__init__()
        self.setObjectName("seg")
        lay = QtWidgets.QHBoxLayout(self)
        lay.setContentsMargins(px(2), px(2), px(2), px(2))
        lay.setSpacing(px(2))
        self.group = QtWidgets.QButtonGroup(self)
        self.group.setExclusive(True)
        for i, text in enumerate(labels, 1):
            b = QtWidgets.QToolButton()
            b.setObjectName("segbtn")
            b.setText(text)
            b.setCheckable(True)
            b.setFocusPolicy(Qt.StrongFocus)
            if tips:
                b.setToolTip(tips[i - 1])
            self.group.addButton(b, i)
            lay.addWidget(b)
        self.group.idClicked.connect(self.changed.emit)
        self.setSizePolicy(QtWidgets.QSizePolicy.Maximum, QtWidgets.QSizePolicy.Fixed)

    def value(self):
        return self.group.checkedId()

    def set_value(self, i):
        b = self.group.button(i)
        if b is not None and not b.isChecked():
            b.setChecked(True)


class Section(QtWidgets.QFrame):
    """A panel with a title row that folds it away. Folded or not is remembered between sessions."""

    def __init__(self, title, key, settings, folded=False, tone="other"):
        super().__init__()
        self.setObjectName("section")
        self.key = key
        self.settings = settings
        outer = QtWidgets.QVBoxLayout(self)
        outer.setContentsMargins(0, 0, 0, 0)
        outer.setSpacing(0)
        self.head = QtWidgets.QFrame()
        self.head.setObjectName("sectionHead")
        self.head.setStyleSheet("QFrame#sectionHead { background: %s; border-top-left-radius: %dpx; "
                                "border-top-right-radius: %dpx; }" % (TONES[tone], px(4), px(4)))
        head = QtWidgets.QHBoxLayout(self.head)
        head.setContentsMargins(px(10), px(3), px(8), px(3))
        head.setSpacing(px(4))
        self.chevron = QtWidgets.QToolButton()
        self.chevron.setObjectName("chevron")
        self.chevron.setIconSize(QtCore.QSize(px(14), px(14)))
        self.chevron.setFocusPolicy(Qt.NoFocus)
        self.chevron.clicked.connect(self.toggle)
        self.title = QtWidgets.QToolButton()
        self.title.setObjectName("titlebtn")
        self.title.setText(title)
        self.title.setToolTip("Click to fold or open this panel.")
        self.title.clicked.connect(self.toggle)
        head.addWidget(self.chevron)
        head.addWidget(self.title)
        head.addStretch(1)
        self.head_tools = QtWidgets.QHBoxLayout()
        self.head_tools.setSpacing(px(4))
        head.addLayout(self.head_tools)
        outer.addWidget(self.head)
        self.body = QtWidgets.QWidget()
        self.lay = QtWidgets.QVBoxLayout(self.body)
        self.lay.setContentsMargins(px(12), px(8), px(12), px(10))
        self.lay.setSpacing(px(7))
        outer.addWidget(self.body)
        saved = settings.value("folded/" + key)
        self.set_folded(folded if saved is None else saved in (True, "true"))

    def add_tool(self, w):
        self.head_tools.addWidget(w)

    def set_title(self, text):
        self.title.setText(text)

    def set_folded(self, folded):
        self.body.setVisible(not folded)
        self.chevron.setIcon(icon("right" if folded else "down", TEXT))
        for i in range(self.head_tools.count()):
            w = self.head_tools.itemAt(i).widget()
            if w is not None:
                w.setVisible(not folded)
        self.settings.setValue("folded/" + self.key, folded)

    def toggle(self):
        self.set_folded(self.body.isVisible())


class SlotButton(QtWidgets.QPushButton):
    """One part of the selected car. Click picks it, double-click selects it in the scene, drag it onto another
    part or onto another car in the list to swap them."""

    def __init__(self, panel, car, slot, text):
        super().__init__(text)
        self.setObjectName("slot")
        self.setCheckable(True)
        self.setAcceptDrops(True)
        self.panel = panel
        self.car = car
        self.slot = slot
        self.full = text
        self._press = None
        self.setMinimumWidth(px(40))
        self.setSizePolicy(QtWidgets.QSizePolicy.Ignored, QtWidgets.QSizePolicy.Fixed)

    def resizeEvent(self, e):
        self.setText(self.fontMetrics().elidedText(self.full, Qt.ElideMiddle, max(10, self.width() - 14)))
        super().resizeEvent(e)

    def mousePressEvent(self, e):
        if e.button() == Qt.LeftButton:
            self._press = e.position().toPoint() if hasattr(e, "position") else e.pos()
        super().mousePressEvent(e)

    def mouseMoveEvent(self, e):
        pos = e.position().toPoint() if hasattr(e, "position") else e.pos()
        if self._press is not None and (pos - self._press).manhattanLength() >= QtWidgets.QApplication.startDragDistance():
            self._press = None
            drag = QtGui.QDrag(self)
            data = QtCore.QMimeData()
            data.setData(SLOT_MIME, QtCore.QByteArray(("%d_%d" % (self.car, self.slot)).encode()))
            drag.setMimeData(data)
            (drag.exec if hasattr(drag, "exec") else drag.exec_)(Qt.MoveAction)
            return
        super().mouseMoveEvent(e)

    def mouseDoubleClickEvent(self, e):
        self.panel.show_part(self.car, self.slot)

    def dragEnterEvent(self, e):
        if e.mimeData().hasFormat(SLOT_MIME):
            e.acceptProposedAction()

    def dropEvent(self, e):
        a = bytes(e.mimeData().data(SLOT_MIME)).decode().split("_")
        self.panel.swap((int(a[0]), int(a[1])), (self.car, self.slot))
        e.acceptProposedAction()


class CarTree(QtWidgets.QTreeWidget):
    """The car list. A part dropped on a car swaps with that car's same part."""

    def __init__(self, panel):
        super().__init__()
        self.panel = panel
        self.setAcceptDrops(True)
        self.viewport().setAcceptDrops(True)

    def dragEnterEvent(self, e):
        if e.mimeData().hasFormat(SLOT_MIME):
            e.acceptProposedAction()

    def dragMoveEvent(self, e):
        if e.mimeData().hasFormat(SLOT_MIME):
            e.acceptProposedAction()

    def dropEvent(self, e):
        pos = e.position().toPoint() if hasattr(e, "position") else e.pos()
        item = self.itemAt(pos)
        car = item.data(0, Qt.UserRole) if item is not None else None
        if car:
            a = bytes(e.mimeData().data(SLOT_MIME)).decode().split("_")
            self.panel.swap((int(a[0]), int(a[1])), (car, 0))
            e.acceptProposedAction()


class CarRigPanel(QtWidgets.QWidget):
    def __init__(self, dock):
        super().__init__()
        self.dock = dock
        self.setObjectName("v1root")
        self.setAttribute(Qt.WA_StyledBackground, True)
        self.mx = Bridge()
        self.settings = QtCore.QSettings("Visualisation One", "V1 Simple Car Rig")
        self.state = {}
        self._raw = None
        self._busy = False
        self._updating = False
        self._failures = 0
        self.setStyleSheet(style_sheet())

        root = QtWidgets.QVBoxLayout(self)
        root.setContentsMargins(0, 0, 0, 0)
        root.setSpacing(0)
        root.addWidget(self._header())

        self.scroll = QtWidgets.QScrollArea()
        self.scroll.setWidgetResizable(True)
        self.scroll.setHorizontalScrollBarPolicy(Qt.ScrollBarAlwaysOff)
        inner = QtWidgets.QWidget()
        inner.setObjectName("v1scroll")
        inner.setAttribute(Qt.WA_StyledBackground, True)
        self.columns = QtWidgets.QBoxLayout(QtWidgets.QBoxLayout.LeftToRight, inner)
        self.columns.setContentsMargins(px(10), 0, px(10), px(10))
        self.columns.setSpacing(px(4))
        self.left = QtWidgets.QVBoxLayout()
        self.left.setSpacing(px(4))
        self.right = QtWidgets.QVBoxLayout()
        self.right.setSpacing(px(4))
        self.columns.addLayout(self.left, 1)
        self.columns.addLayout(self.right, 1)
        self.scroll.setWidget(inner)
        root.addWidget(self.scroll, 1)
        # Build, Refresh and Remove stay fixed at the bottom, whatever is scrolled or folded above.
        root.addWidget(self._build())

        self.left.addWidget(self._cars())
        self.left.addWidget(self._selected_car())
        self.left.addWidget(self._paths())
        self.left.addWidget(self._ground())
        self.left.addWidget(self._options())
        self.left.addStretch(1)
        self.right.addWidget(self._presets())
        self.right.addWidget(self._edit_rig())
        self.right.addWidget(self._masks())
        self.right.addWidget(self._bake())
        # Testing is for checking builds, not everyday use: ten quick clicks on the V1 logo show or hide it.
        self.sec_testing = self._testing()
        self.sec_testing.setVisible(False)
        self.logo_clicks = []
        self.right.addWidget(self.sec_testing)
        self.right.addWidget(self._about())
        self.right.addStretch(1)
        root.addWidget(self._status_bar())

        self.timer = QtCore.QTimer(self)
        self.timer.setInterval(500)
        self.timer.timeout.connect(self.poll)
        self.timer.start()
        self.poll(force=True)
        try:
            self.fill_presets()
        except (OSError, MaxError) as e:
            print("V1 Car Rig panel: presets folder: " + str(e))

    # ---- layout -------------------------------------------------------------------------------------------

    def _header(self):
        w = QtWidgets.QWidget()
        lay = QtWidgets.QHBoxLayout(w)
        lay.setContentsMargins(px(16), px(8), px(10), px(8))
        lay.setSpacing(px(8))
        brand = ClickLabel("Visualisation One")
        brand.setObjectName("brand")
        brand.clicked.connect(self.logo_clicked)
        lay.addWidget(brand)
        lay.addWidget(label("Car Rig"))
        lay.addStretch(1)
        self.lbl_counts = label("")
        lay.addWidget(self.lbl_counts)
        lay.addWidget(button("Classic", "Shows the classic MaxScript window as well. Both stay in step. Shift+click "
                             "the SCR button to open only the classic window.", self.show_classic))
        lay.addWidget(button("Guide", "How to name and set up the cars, step by step.",
                             lambda: self.act("MaxCarRig_UI.doGuide()")))
        return w

    def _status_bar(self):
        w = QtWidgets.QFrame()
        w.setObjectName("statusbar")
        lay = QtWidgets.QHBoxLayout(w)
        lay.setContentsMargins(px(16), px(4), px(16), px(6))
        self.lbl_status = label("Ready")
        self.lbl_scene = label("")
        lay.addWidget(self.lbl_status, 1)
        lay.addWidget(self.lbl_scene)
        self.dd_fps = QtWidgets.QComboBox()
        self.dd_fps.setToolTip("The scene's frame rate. Animation keeps its timing in seconds, so car speeds stay the "
                               "same; frame numbers change.")
        self.dd_fps.setAccessibleName("Scene frame rate")
        self.dd_fps.activated.connect(self.pick_fps)
        lay.addWidget(self.dd_fps)
        self.lbl_range = label("")
        lay.addWidget(self.lbl_range)
        return w

    def _cars(self):
        sec = Section("Cars", "cars", self.settings, tone="setup")
        sec.add_tool(button("Detect", "Finds every car not rigged yet by name, and lists splines named PATH. Several "
                            "cars: give each car's parts one prefix (RED_BODY, RED_FRONT_LEFT, RED_CAR_PATH) or one "
                            "number (BODY_2, FRONT_LEFT_2, CAR_PATH_2).", lambda: self.act("MaxCarRig_UI.doDetect()")))
        sec.add_tool(button("Add selected", "Adds the objects selected in the viewport as one car. Wheels inside it "
                            "are found by name; pick the rest in the list.",
                            lambda: self.act("MaxCarRig_UI.doAddSelected()")))
        self.tree = CarTree(self)
        self.tree.setColumnCount(4)
        self.tree.setHeaderLabels(["Car", "ID", "Speed", "Status"])
        self.tree.setRootIsDecorated(False)
        self.tree.setIndentation(0)
        self.tree.setSelectionMode(QtWidgets.QAbstractItemView.ExtendedSelection)
        self.tree.setIconSize(QtCore.QSize(px(12), px(12)))
        self.tree.setToolTip("Ctrl+click or Shift+click picks several cars. Drag a part onto another part, or onto "
                             "another car, to swap them.")
        hdr = self.tree.header()
        hdr.setStretchLastSection(False)
        hdr.setSectionResizeMode(0, QtWidgets.QHeaderView.Stretch)
        for col, width in ((1, 44), (2, 110), (3, 120)):
            hdr.setSectionResizeMode(col, QtWidgets.QHeaderView.Fixed)
            self.tree.setColumnWidth(col, width)
        self.tree.itemSelectionChanged.connect(self.on_tree_selection)
        self.tree.itemDoubleClicked.connect(self.on_tree_double)
        sec.lay.addWidget(self.tree)

        row = QtWidgets.QHBoxLayout()
        row.setSpacing(px(4))
        row.addWidget(icon_button("target", "Pick part: select a part of the car above, then pick its object in a "
                                  "viewport.", self.pick_part))
        row.addWidget(icon_button("close", "Clear part: empties the selected part of the car.",
                                  lambda: self.act("MaxCarRig_UI.doClearSlot()")))
        row.addWidget(icon_button("trash", "Remove car: takes the selected cars off the list. Rigs stay in the scene.",
                                  lambda: self.act("MaxCarRig_UI.doRemoveCars()")))
        row.addStretch(1)
        row.addWidget(label("BOTTOM"))
        row.addWidget(button("Pick", "Set BOTTOM: pick the helper (or any object) that marks where this car meets "
                             "the ground.", self.pick_bottom))
        row.addWidget(button("Make", "Makes a BOTTOM helper under the selected car's tyres and selects it, so you "
                             "can move it before building.", lambda: self.act("MaxCarRig_UI.doMakeBottom()")))
        sec.lay.addLayout(row)
        return sec

    def _selected_car(self):
        sec = Section("Selected car", "selected", self.settings, tone="setup")
        self.sec_selected = sec
        grid = QtWidgets.QGridLayout()
        grid.setHorizontalSpacing(px(8))
        grid.setVerticalSpacing(px(4))
        self.btn_colour = QtWidgets.QPushButton()
        self.btn_colour.setObjectName("swatch")
        self.btn_colour.setToolTip("The car's colour. Its rig (rectangle, BOTTOM, helpers, tyre outlines, proxy) is "
                                   "drawn in it.")
        self.btn_colour.setAccessibleName("Car colour")
        self.btn_colour.clicked.connect(self.pick_colour)
        self.sp_matte = spin(0, 999, tip="Matte ID: the car's Object ID (G-Buffer) for MultiMatte. 0 = none.")
        self.sp_speed = spin(0, 500, 1, tip="Cruise speed. 0 = fit the timeline. A built car's rig changes at once.")
        self.dd_unit = QtWidgets.QComboBox()
        self.dd_unit.addItems(["km/h", "mph", "m/s"])
        self.dd_unit.setToolTip("Speed unit.")
        self.sp_frames = spin(0, 1000000, tip="Run frames at the scene's frame rate. 0 = until the car reaches the end "
                                              "of its spline. Short of the spline the car stops part way; past its "
                                              "end it arrives early and waits.")
        fields = (("Colour", self.btn_colour), ("Matte ID", self.sp_matte), ("Speed", self.sp_speed),
                  ("Unit", self.dd_unit), ("Frames", self.sp_frames))
        for col, (text, w) in enumerate(fields):
            grid.addWidget(label(text, "small"), 0, col)
            grid.addWidget(w, 1, col)
            grid.setColumnStretch(col, 1)
        self.sp_matte.editingFinished.connect(self.set_matte)
        self.sp_speed.editingFinished.connect(lambda: self.set_speed("speed"))
        self.sp_frames.editingFinished.connect(lambda: self.set_speed("frames"))
        self.dd_unit.activated.connect(lambda i: self.set_speed("unit"))
        sec.lay.addLayout(grid)
        return sec

    def _paths(self):
        sec = Section("Paths", "paths", self.settings, tone="setup")
        sec.add_tool(icon_button("plus", "Add the splines selected in the viewport.",
                                 lambda: self.act("MaxCarRig_UI.doPathAdd()")))
        sec.add_tool(icon_button("minus", "Take the highlighted path off the list (the spline stays in the scene).",
                                 self.remove_path))
        sec.add_tool(icon_button("search", "Find every spline with PATH in its name (PATH1, PATH_2, CAR PATH...).",
                                 lambda: self.act("MaxCarRig_UI.doPathFind()")))
        sec.add_tool(icon_button("target", "Pick any spline in the scene to add it.", self.pick_traffic_path))
        self.paths = QtWidgets.QTreeWidget()
        self.paths.setColumnCount(3)
        self.paths.setHeaderLabels(["Path", "Length", "Cars"])
        self.paths.setRootIsDecorated(False)
        self.paths.setIndentation(0)
        hdr = self.paths.header()
        hdr.setStretchLastSection(True)
        hdr.setSectionResizeMode(0, QtWidgets.QHeaderView.Stretch)
        hdr.setSectionResizeMode(1, QtWidgets.QHeaderView.Fixed)
        hdr.setSectionResizeMode(2, QtWidgets.QHeaderView.Fixed)
        self.paths.setColumnWidth(1, 90)
        self.paths.setColumnWidth(2, 150)
        sec.lay.addWidget(self.paths)
        # The path picked here is the one Traffic (below) shows and changes.
        self.paths.currentItemChanged.connect(self.path_picked)
        row = QtWidgets.QHBoxLayout()
        row.setSpacing(px(6))
        row.addWidget(button("Place cars", "Puts the cars on the listed paths. One path: every car drives it. Several: "
                             "cars are spread over them at random, evenly.", lambda: self.act("MaxCarRig_UI.doPlace()")))
        row.addWidget(button("Random starts", "Gives the picked cars (or all cars) a random start point along the path "
                             "they have now. Built rigs move at once.", lambda: self.act("MaxCarRig_UI.doStarts()")))
        row.addWidget(button("Shuffle", "Deals the cars out over the listed paths again, in a new random order.",
                             lambda: self.act("MaxCarRig_UI.spreadCars MaxCarRig_UI.cbSpreadBuilt.checked "
                                              "MaxCarRig_UI.cbSpreadGap.checked")))
        sec.lay.addLayout(row)
        row = QtWidgets.QHBoxLayout()
        self.cb_spread_built = checkbox("Built rigs too", "Place cars and Shuffle also move cars that are already "
                                        "rigged (each rig is rebuilt, settings and keys kept).")
        self.cb_spread_gap = checkbox("Random starts", "Place cars also gives each car a random start point along "
                                      "its path.")
        self.cb_spread_built.clicked.connect(lambda st: self.set_flag("cbSpreadBuilt", st))
        self.cb_spread_gap.clicked.connect(lambda st: self.set_flag("cbSpreadGap", st))
        row.addWidget(self.cb_spread_built)
        row.addWidget(self.cb_spread_gap)
        row.addStretch(1)
        sec.lay.addLayout(row)
        self._traffic(sec)
        return sec

    def _ground(self):
        sec = Section("Ground", "ground", self.settings, tone="ground")
        self.sec_ground = sec
        sec.add_tool(icon_button("plus", "Add the objects selected in the viewport.",
                                 lambda: self.act("MaxCarRig_UI.doGroundAdd()")))
        sec.add_tool(icon_button("minus", "Take the highlighted object off the list.", self.remove_ground))
        sec.add_tool(icon_button("close", "Empty the list.", lambda: self.act("MaxCarRig_UI.doGroundClear()")))
        row = QtWidgets.QHBoxLayout()
        self.seg_ground = Segmented(["Include", "Exclude"], ["The tyres ride on the listed objects.",
                                                             "The tyres ride on everything but the listed objects."])
        self.seg_ground.changed.connect(lambda i: self.act(
            "(MaxCarRig_UI.rbGround.state = %d; MaxCarRig_UI.logLine (\"Ground \" + MaxCarRig_UI.groundNames[%d]))" % (i, i)))
        row.addWidget(self.seg_ground)
        row.addStretch(1)
        row.addWidget(label("Ray start"))
        self.sp_ray = spin(0, 1e6, 1, tip="How far above the spline the ground rays start. Raise it if the road sits "
                                          "above the spline.")
        self.sp_ray.setMinimumWidth(px(110))
        self.sp_ray.editingFinished.connect(lambda: self.set_value("spRay", self.sp_ray.value(), "ray"))
        row.addWidget(self.sp_ray)
        sec.lay.addLayout(row)
        self.ground_chips = ChipList("Click to highlight, then press - to take it off the list.")
        self.lbl_no_ground = label("No ground listed: Detect fills it from CAR SURFACE objects, or select objects and press +.")
        self.lbl_no_ground.setWordWrap(True)
        sec.lay.addWidget(self.ground_chips)
        sec.lay.addWidget(self.lbl_no_ground)
        return sec

    def _options(self):
        sec = Section("Options", "options", self.settings, folded=True, tone="ground")
        self.sec_options = sec
        grid = QtWidgets.QGridLayout()
        grid.setHorizontalSpacing(px(8))
        grid.setVerticalSpacing(px(4))
        self.dd_centre = QtWidgets.QComboBox()
        self.dd_centre.addItems(["Pivot point", "Tyre centre"])
        self.dd_centre.setToolTip("Where each wheel turns: its pivot, or the middle of the tyre.")
        self.dd_fwd = QtWidgets.QComboBox()
        self.dd_fwd.addItems(["+X", "-X", "+Y", "-Y"])
        self.dd_fwd.setToolTip("The world direction the car's nose points. With four wheels found, the wheels decide.")
        self.sp_ahead = spin(0, 1e6, 1, tip="How far ahead along the spline the car aims. More is smoother, less "
                                            "follows bends tighter.")
        self.sp_steer = spin(0, 89, 1, "°", "Most the front wheels turn, in degrees.")
        self.sp_bank = spin(-500, 500, 1, tip="Body lean in turns, degrees per g.")
        fields = (("Wheel centre", self.dd_centre), ("Front faces", self.dd_fwd), ("Look ahead", self.sp_ahead),
                  ("Max steer", self.sp_steer), ("Bank", self.sp_bank))
        for col, (text, w) in enumerate(fields):
            grid.addWidget(label(text, "small"), 0, col)
            grid.addWidget(w, 1, col)
            grid.setColumnStretch(col, 1)
        self.dd_centre.activated.connect(lambda i: self.set_value("ddCentre.selection", i + 1, "centre", raw=True))
        self.dd_fwd.activated.connect(lambda i: self.set_value("ddFwd.selection", i + 1, "fwd", raw=True))
        self.sp_ahead.editingFinished.connect(lambda: self.set_value("spAhead", self.sp_ahead.value(), "ahead"))
        self.sp_steer.editingFinished.connect(lambda: self.set_value("spSteer", self.sp_steer.value(), "steer"))
        self.sp_bank.editingFinished.connect(lambda: self.set_value("spBank", self.sp_bank.value(), "bank"))
        sec.lay.addLayout(grid)
        return sec

    def _build(self):
        w = QtWidgets.QFrame()
        w.setObjectName("footer")
        lay = QtWidgets.QVBoxLayout(w)
        lay.setContentsMargins(px(20), px(8), px(20), px(8))
        lay.setSpacing(px(6))
        row = QtWidgets.QHBoxLayout()
        row.addWidget(label("Mode"))
        self.seg_mode = Segmented(["Simple", "Body", "Per wheel"],
                                  ["Rides the spline only.", "One BOTTOM sits on the ground.",
                                   "Each wheel sits on the ground. Follows kerbs and bumps best."])
        self.seg_mode.changed.connect(lambda i: self.act(
            "(MaxCarRig_UI.rbMode.state = %d; MaxCarRig_UI.logLine (\"Mode \" + MaxCarRig_UI.modeNames[%d]); "
            "MaxCarRig_UI.refreshUI())" % (i, i)))
        row.addWidget(self.seg_mode)
        row.addStretch(1)
        self.cb_all = checkbox("All cars", "Build, Refresh and Remove act on every car in the list or rig in the "
                               "scene, not just the selected one.")
        self.cb_all.clicked.connect(lambda st: self.set_flag("cbAllCars", st))
        row.addWidget(self.cb_all)
        lay.addLayout(row)
        row = QtWidgets.QHBoxLayout()
        row.setSpacing(px(6))
        self.btn_build = button("Build", "Builds the selected cars (Simple: rides the spline; Body: one BOTTOM on the "
                                "ground; Per wheel: each wheel on the ground).",
                                self.build, primary=True)
        self.btn_refresh = button("Refresh", "Rebuilds the selected rig with the current tool, keeping its settings, "
                                  "keys and mode.", lambda: self.act("MaxCarRig_UI.doRefresh()"))
        self.btn_remove = button("Remove", "Deletes the selected rig and puts the car back where it was.",
                                 lambda: self.act("MaxCarRig_UI.doRemove()"))
        row.addWidget(self.btn_build, 3)
        row.addWidget(self.btn_refresh, 1)
        row.addWidget(self.btn_remove, 1)
        lay.addLayout(row)
        row = QtWidgets.QHBoxLayout()
        self.cb_layers = checkbox("Own layers", "Each rig and its car go on a layer of their own.")
        self.cb_proxies = checkbox("Proxies", "Every rig shows a simple car shape instead of the real car (renders use "
                                   "the real car).")
        self.cb_fast = checkbox("Fast preview", "Sets every rig's Collision detail to 4 for quicker playback and keeps "
                                "the old value. Untick before rendering or baking.")
        self.cb_layers.clicked.connect(lambda st: self.set_flag("cbRigLayer", st))
        self.cb_proxies.clicked.connect(lambda st: self.act(
            "(MaxCarRig_UI.cbProxy.checked = %s; undo \"Car rig proxies\" on (MaxCarRig_UI.setProxies %s))" % (mxb(st), mxb(st))))
        self.cb_fast.clicked.connect(lambda st: self.act(
            "(MaxCarRig_UI.cbFast.checked = %s; MaxCarRig_UI.doFast %s)" % (mxb(st), mxb(st))))
        for c in (self.cb_layers, self.cb_proxies, self.cb_fast):
            row.addWidget(c)
        row.addStretch(1)
        lay.addLayout(row)
        return w

    def _presets(self):
        sec = Section("Presets", "presets", self.settings, tone="edit")
        self.active_rig = None
        row = QtWidgets.QHBoxLayout()
        row.setSpacing(px(6))
        self.dd_preset = QtWidgets.QComboBox()
        self.dd_preset.setToolTip("Saved presets. A preset holds the build settings (mode, ground, ray start, options, "
                                  "layers, proxies, fast preview), Paths ticks, Render masks, a car speed and the "
                                  "selected rig's Car Rig settings (presets, steering, ease, bank, suspension, "
                                  "collision detail, corners, camera, display).")
        self.dd_preset.setSizePolicy(QtWidgets.QSizePolicy.Expanding, QtWidgets.QSizePolicy.Fixed)
        self.dd_preset.activated.connect(lambda i: setattr(self, "active_rig", None))
        row.addWidget(self.dd_preset, 1)
        row.addWidget(button("Load", "Sets the panel from the preset. Its speed goes to the picked cars, its rig "
                             "settings to the selected rigs and to every rig you build while it stays loaded.",
                             self.load_preset))
        row.addWidget(button("Save", "Saves the panel's settings, the selected car's speed and the selected rig's "
                             "settings as a preset.", self.save_preset))
        row.addWidget(icon_button("trash", "Delete the preset picked in the list.", self.delete_preset))
        sec.lay.addLayout(row)
        return sec

    def _edit_rig(self):
        sec = Section("Edit rig", "edit", self.settings, tone="edit")
        self.sec_edit = sec
        self.lbl_edit_rig = label("")
        sec.add_tool(self.lbl_edit_rig)
        self.lbl_edit_hint = label("Select a rig rectangle (..._CarRig) to change it. Settings and keys are kept.")
        self.lbl_edit_hint.setWordWrap(True)
        sec.lay.addWidget(self.lbl_edit_hint)
        self.edit_body = QtWidgets.QWidget()
        lay = QtWidgets.QVBoxLayout(self.edit_body)
        lay.setContentsMargins(0, 0, 0, 0)
        lay.setSpacing(px(7))
        row = QtWidgets.QHBoxLayout()
        row.setSpacing(px(8))
        row.addWidget(label("Ground"), 0, Qt.AlignTop)
        self.edit_chips = ChipList("Click to highlight, then press - to take it off this rig's ground.")
        row.addWidget(self.edit_chips, 1)
        self.lbl_edit_noground = label("none")
        row.addWidget(self.lbl_edit_noground, 1, Qt.AlignTop)
        row.addWidget(icon_button("plus", "Add the objects selected in the viewport to this rig's ground. Select rig "
                                  "rectangles too to add it to several rigs.", lambda: self.act("MaxCarRig_Change.doEditAdd()")),
                      0, Qt.AlignTop)
        row.addWidget(icon_button("minus", "Take the highlighted object off this rig's ground.", self.remove_edit_ground),
                      0, Qt.AlignTop)
        lay.addLayout(row)
        row = QtWidgets.QHBoxLayout()
        row.setSpacing(px(6))
        row.addWidget(button("New spline", "Pick a new spline for the selected rigs (or the rig shown here).",
                             self.pick_edit_path))
        row.addWidget(button("Make BOTTOM", "Puts a new BOTTOM under the car and uses it, then selects it. Move it if "
                             "the car sits too high or low, then press Update rig from helpers on the rig.",
                             lambda: self.act("MaxCarRig_Change.doEditMakeBottom()")))
        row.addWidget(button("Pick BOTTOM", "Place a helper where the car should meet the ground (at the current "
                             "frame), then pick it.", self.pick_edit_bottom))
        row.addWidget(button("CAR SURFACE", "Adds every object named CAR SURFACE to this rig's ground.",
                             lambda: self.act("MaxCarRig_Change.doEditSurf()")))
        lay.addLayout(row)
        row = QtWidgets.QHBoxLayout()
        row.setSpacing(px(6))
        row.addWidget(button("Refresh ground", "Edited the road (made it longer, moved a kerb)? Reads the ground again "
                             "for this rig and every rig sharing its ground. Nothing is rebuilt.",
                             lambda: self.act("MaxCarRig_Change.doEditGround()"), primary=True), 1)
        row.addWidget(button("Add ground under spline", "Adds everything this rig's spline runs over that is not ground "
                             "yet, such as a new road piece.", lambda: self.act("MaxCarRig_Change.doEditFind()")), 1)
        lay.addLayout(row)
        row = QtWidgets.QHBoxLayout()
        row.addWidget(label("Mode"))
        self.seg_edit_mode = Segmented(["Simple", "Body", "Per wheel"],
                                       ["Spline only.", "One BOTTOM on the ground.", "Four wheels on the ground."])
        self.seg_edit_mode.changed.connect(lambda i: self.act("MaxCarRig_Change.rbEditMode.state = %d" % i))
        row.addWidget(self.seg_edit_mode)
        row.addStretch(1)
        row.addWidget(button("Apply", "Rebuilds this rig in the mode picked. Per wheel needs four wheels and ground.",
                             lambda: self.act("MaxCarRig_Change.doEditMode()")))
        lay.addLayout(row)
        grid = QtWidgets.QGridLayout()
        grid.setHorizontalSpacing(px(8))
        grid.setVerticalSpacing(px(4))
        self.sp_off = {}
        tips = {"offSide": "Moves the car sideways off the spline (left is plus).",
                "offFwd": "Moves the car along the spline.",
                "offZ": "Moves the car up or down from the ground."}
        for col, (key, text) in enumerate((("offSide", "Side"), ("offFwd", "Forward"), ("offZ", "Height"))):
            w = spin(-1e6, 1e6, 1, tip=tips[key] + " Changes every selected rig; with Auto Key on it sets a key.")
            w.editingFinished.connect(lambda k=key: self.set_offset(k))
            self.sp_off[key] = w
            grid.addWidget(label(text, "small"), 0, col)
            grid.addWidget(w, 1, col)
            grid.setColumnStretch(col, 1)
        lay.addLayout(grid)
        sec.lay.addWidget(self.edit_body)
        return sec

    def _traffic(self, sec):
        """Instances sit in Paths, as a mode of the path picked above (like a scatter along a spline): on or off,
        a number, an offset, and the rigged cars to pick from at random. The same settings are on each rig's Car Rig
        modifier (instances on this spline)."""
        row = QtWidgets.QHBoxLayout()
        self.cb_tr_on = checkbox("Instances", "Fills the path picked above with instanced copies of the ticked "
                                 "rigged cars. Build, Random starts and Shuffle update them. Untick to take them off.")
        self.cb_tr_on.clicked.connect(lambda st: self.act("MaxCarRig_Traffic.pyTrSet #on %s" % mxb(st)))
        row.addWidget(self.cb_tr_on)
        self.lbl_tr_title = label("")
        row.addWidget(self.lbl_tr_title)
        row.addStretch(1)
        self.lbl_traffic = label("")
        row.addWidget(self.lbl_traffic)
        sec.lay.addSpacing(px(4))
        sec.lay.addLayout(row)
        self.tr_body = QtWidgets.QWidget()
        lay = QtWidgets.QVBoxLayout(self.tr_body)
        lay.setContentsMargins(0, 0, 0, 0)
        lay.setSpacing(px(6))
        self.tr_cars = QtWidgets.QListWidget()
        self.tr_cars.setToolTip("Tick the rigged cars to use. Each instance is a random one of them.")
        self.tr_cars.itemChanged.connect(self.tick_traffic)
        lay.addWidget(self.tr_cars)
        row = QtWidgets.QHBoxLayout()
        row.setSpacing(px(8))
        self.sp_tr = {}
        for key, text, lo, hi, dec, suffix, tip in (
                ("count", "Number", 1, 500, 0, "", "How many cars on this path. Fewer are made if the path fills up."),
                ("gap", "Offset", 1, 10000, 1, "m", "The gap from one car's front to the next. Each gap also gets up "
                 "to half as much again at random, so it looks natural.")):
            w = spin(lo, hi, dec, suffix, tip)
            w.editingFinished.connect(lambda k=key: self.set_traffic(k))
            self.sp_tr[key] = w
            row.addWidget(label(text))
            row.addWidget(w, 1)
        row.addWidget(button("Update", "Makes this path's instances again now (Build does it too).",
                             lambda: self.act("MaxCarRig_Traffic.doMake()"), primary=True), 1)
        lay.addLayout(row)
        sec.lay.addWidget(self.tr_body)

    def tr_body_enabled(self, tr):
        # Instances need the tool's Traffic part running, a path, and at least one built car; the label says
        # which is missing so a greyed-out box is never a mystery.
        if tr is None:
            why = "Instances didn't start: Testing > Log has the reason"
        elif not 1 <= tr["path"] <= len(tr["paths"]):
            why = "Add or detect a path first"
        elif not tr["cars"]:
            why = "Build a car first: instances copy rigged cars"
        else:
            why = ""
        self.cb_tr_on.setEnabled(not why)
        self.tr_body.setEnabled(not why)
        self.cb_tr_on.setToolTip(why or "Fill this path with copies of the ticked cars.")
        if why:
            self.lbl_traffic.setText(why)

    def path_picked(self, item, _old):
        if self._updating or item is None:
            return
        self.later("MaxCarRig_Traffic.pyTrPath %d" % (self.paths.indexOfTopLevelItem(item) + 1))

    def pick_traffic_path(self):
        self.lbl_status.setText("Pick a spline in a viewport. Right-click or Esc cancels.")
        self.act("(local o = pickObject filter:MaxCarRig_UI.shapeFilt; if isValidNode o do (MaxCarRig_UI.addPaths #(o); "
                 "try (MaxCarRig_Traffic.doTrPick o) catch ()))")
        self.lbl_status.setText("Ready")

    def tick_traffic(self, _item):
        if self._updating:
            return
        ids = [i + 1 for i in range(self.tr_cars.count()) if self.tr_cars.item(i).checkState() == Qt.Checked]
        self.later("MaxCarRig_Traffic.pyTrCars %s" % mx_ints(ids))

    def set_traffic(self, key):
        if self._updating:
            return
        tr = self.state.get("traffic")
        v = self.sp_tr[key].value()
        if tr is None or abs(float(tr[key]) - v) < 1e-6:
            return
        self.act("MaxCarRig_Traffic.pyTrSet #%s (%s)" % (key, int(v) if key == "count" else v))

    def show_traffic(self, tr):
        names = tr["paths"]
        k = tr["path"]
        self.lbl_tr_title.setText("on " + names[k - 1] if 1 <= k <= len(names) else "")
        self.cb_tr_on.setChecked(tr["on"])
        self.tr_body.setVisible(tr["on"])
        # The Paths list shows the path Traffic is on when nothing is picked there yet.
        if self.paths.currentItem() is None and 1 <= k <= self.paths.topLevelItemCount():
            self.paths.blockSignals(True)
            self.paths.setCurrentItem(self.paths.topLevelItem(k - 1))
            self.paths.blockSignals(False)
        ticked = set(tr["ticked"])
        self.tr_cars.blockSignals(True)
        if [self.tr_cars.item(i).text() for i in range(self.tr_cars.count())] != tr["cars"]:
            self.tr_cars.clear()
            for name in tr["cars"]:
                item = QtWidgets.QListWidgetItem(name)
                item.setFlags(item.flags() | Qt.ItemIsUserCheckable)
                self.tr_cars.addItem(item)
        for i in range(self.tr_cars.count()):
            self.tr_cars.item(i).setCheckState(Qt.Checked if i + 1 in ticked else Qt.Unchecked)
        self.tr_cars.blockSignals(False)
        rows = max(2, min(6, self.tr_cars.count()))
        self.tr_cars.setFixedHeight(rows * max(self.tr_cars.sizeHintForRow(0), px(22)) + px(8))
        for key, w in self.sp_tr.items():
            set_spin(w, tr[key])
        self.lbl_traffic.setText("%d instance%s" % (tr["copies"], "" if tr["copies"] == 1 else "s") if tr["copies"] else "")

    def _masks(self):
        sec = Section("Render masks", "masks", self.settings, folded=True, tone="output")
        sec.add_tool(label("MultiMatte"))
        row = QtWidgets.QHBoxLayout()
        self.seg_matte = Segmented(["One ID", "Per car", "Random"],
                                   ["Every car gets the same Object ID.", "Each car gets its own ID, counting up.",
                                    "Each car gets a random ID in a range (all different while the range allows)."])
        self.seg_matte.changed.connect(lambda i: self.act(
            "(MaxCarRig_Matte.rbMatte.state = %d; MaxCarRig_Matte.spMatteLast.enabled = %s)" % (i, mxb(i == 3))))
        row.addWidget(self.seg_matte)
        row.addStretch(1)
        row.addWidget(label("From"))
        self.sp_matte_first = spin(1, 999, tip="First Object ID.")
        self.sp_matte_first.setFixedWidth(px(70))
        self.sp_matte_first.editingFinished.connect(
            lambda: self.set_value("MaxCarRig_Matte.spMatteFirst", self.sp_matte_first.value(), ("matte", "first")))
        row.addWidget(self.sp_matte_first)
        self.lbl_matte_to = label("to")
        row.addWidget(self.lbl_matte_to)
        self.sp_matte_last = spin(1, 999, tip="Last Object ID for random IDs.")
        self.sp_matte_last.setFixedWidth(px(70))
        self.sp_matte_last.editingFinished.connect(
            lambda: self.set_value("MaxCarRig_Matte.spMatteLast", self.sp_matte_last.value(), ("matte", "last")))
        row.addWidget(self.sp_matte_last)
        sec.lay.addLayout(row)
        sec.lay.addWidget(button("Set up MultiMatte", "Gives the cars Object IDs and adds MultiMatte render elements "
                                 "(CarRig_MultiMatte_..., three IDs each). Run again to start over. Other render "
                                 "elements are left alone.", lambda: self.act(
                                     "MaxCarRig_UI.setupMatte MaxCarRig_Matte.rbMatte.state "
                                     "MaxCarRig_Matte.spMatteFirst.value MaxCarRig_Matte.spMatteLast.value")))
        return sec

    def _bake(self):
        sec = Section("Bake", "bake", self.settings, folded=True, tone="output")
        row = QtWidgets.QHBoxLayout()
        self.seg_bake = Segmented(["Timeline", "Custom"], ["Bake the whole timeline.", "Bake the frames set here."])
        self.seg_bake.changed.connect(lambda i: self.act(
            "(MaxCarRig_Bake.rbBakeRange.state = %d; MaxCarRig_Bake.doBakeRange %d)" % (i, i)))
        row.addWidget(self.seg_bake)
        row.addStretch(1)
        self.sp_bake_from = spin(-100000, 100000, tip="First frame to bake.")
        self.sp_bake_to = spin(-100000, 100000, tip="Last frame to bake.")
        for w in (self.sp_bake_from, self.sp_bake_to):
            w.setFixedWidth(px(80))
        self.sp_bake_from.editingFinished.connect(
            lambda: self.set_value("MaxCarRig_Bake.spBakeFrom", self.sp_bake_from.value(), ("bake", "from")))
        self.sp_bake_to.editingFinished.connect(
            lambda: self.set_value("MaxCarRig_Bake.spBakeTo", self.sp_bake_to.value(), ("bake", "to")))
        row.addWidget(self.sp_bake_from)
        row.addWidget(label("to"))
        row.addWidget(self.sp_bake_to)
        sec.lay.addLayout(row)
        row = QtWidgets.QHBoxLayout()
        row.setSpacing(px(6))
        self.btn_bake = button("Bake copy", "A keyed copy of the car on its own layer; the live rig is hidden. Unhide "
                               "the rig to change it and bake again.", lambda: self.act("MaxCarRig_Bake.doBake()"))
        self.btn_bake_all = button("Bake for Vantage", "Keys every car part (and rig cameras) on every frame, so V-Ray "
                                   "scene export and Vantage get plain keyframes, not script controllers.",
                                   lambda: self.act("MaxCarRig_Bake.doBakeAll()"))
        row.addWidget(self.btn_bake, 1)
        row.addWidget(self.btn_bake_all, 1)
        sec.lay.addLayout(row)
        row = QtWidgets.QHBoxLayout()
        self.cb_bake_all = checkbox("All rigs", "Both bakes act on every rig in the scene, not just the selected one.")
        self.cb_bake_all.clicked.connect(lambda st: self.act(
            "(MaxCarRig_Bake.cbBakeAllRigs.checked = %s; MaxCarRig_Bake.doBakeAllRigs %s)" % (mxb(st), mxb(st))))
        self.cb_bake_replace = checkbox("Replace rigs", "Bake for Vantage replaces each rig with keys on the car. No "
                                        "live rig is left; undo brings it back.")
        self.cb_bake_replace.clicked.connect(lambda st: self.act("MaxCarRig_Bake.cbBakeReplace.checked = %s" % mxb(st)))
        row.addWidget(self.cb_bake_all)
        row.addWidget(self.cb_bake_replace)
        row.addStretch(1)
        sec.lay.addLayout(row)
        return sec

    def logo_clicked(self):
        now = time.monotonic()
        self.logo_clicks = [t for t in self.logo_clicks if now - t < 4.0] + [now]
        if len(self.logo_clicks) >= 10:
            self.logo_clicks = []
            self.sec_testing.setVisible(not self.sec_testing.isVisible())

    def _testing(self):
        sec = Section("Testing", "testing", self.settings, folded=True)
        self.lbl_test = label("")
        sec.add_tool(self.lbl_test)
        row = QtWidgets.QHBoxLayout()
        row.setSpacing(px(6))
        row.addWidget(button("Steering", "Checks the selected rig's steering and writes it to the log.",
                             lambda: self.act("MaxCarRig_UI.checkSteering()")), 1)
        row.addWidget(button("Speed", "Times each part of the rigs over a few frames, then the viewport redraw. Esc "
                             "stops it.", lambda: self.act("MaxCarRig_UI.speedTest()")), 1)
        row.addWidget(button("Log", "Opens the tool's log.", lambda: self.act("MaxCarRig_UI.openLog()", refresh=False)), 1)
        sec.lay.addLayout(row)
        row = QtWidgets.QHBoxLayout()
        self.seg_test = Segmented(["Test scene", "This scene"], ["The test makes its own scene with three test cars.",
                                                                 "The test builds, changes, bakes and removes rigs in "
                                                                 "this scene."])
        self.seg_test.changed.connect(lambda i: self.act("MaxCarRig_Test.rbTestScene.state = %d" % i))
        row.addWidget(self.seg_test)
        row.addStretch(1)
        row.addWidget(button("Run self-test", "Runs every feature with no pop-ups and logs PASS, WARN or FAIL for each. "
                             "Your scene is held first and put back at the end.",
                             lambda: self.act("MaxCarRig_Test.doSelfTest()")))
        sec.lay.addLayout(row)
        return sec

    def _about(self):
        sec = Section("About", "about", self.settings, folded=True)
        self.lbl_version = label("", "muted")
        sec.lay.addWidget(self.lbl_version)
        legal = label("(c) 2026 Visualisation One. All rights reserved. Provided \"as is\", without warranty. To the "
                      "extent permitted by law, the authors are not liable for any loss or damage from using it. "
                      "Back up your work.", "small")
        legal.setWordWrap(True)
        sec.lay.addWidget(legal)
        row = QtWidgets.QHBoxLayout()
        row.addWidget(label("Size"))
        self.dd_scale = QtWidgets.QComboBox()
        self.dd_scale.addItems(["%d%%" % v for v in SCALES])
        self.dd_scale.setCurrentIndex(SCALES.index(int(round(SCALE * 100))) if int(round(SCALE * 100)) in SCALES else 2)
        self.dd_scale.setToolTip("Makes the whole panel smaller or larger. The panel reopens at the new size.")
        self.dd_scale.activated.connect(self.set_scale)
        row.addWidget(self.dd_scale)
        row.addStretch(1)
        sec.lay.addLayout(row)
        return sec

    def set_scale(self, i):
        self.settings.setValue("scale", SCALES[i])
        QtCore.QTimer.singleShot(0, show)

    def resizeEvent(self, e):
        wide = e.size().width() >= 900
        want = QtWidgets.QBoxLayout.LeftToRight if wide else QtWidgets.QBoxLayout.TopToBottom
        if self.columns.direction() != want:
            self.columns.setDirection(want)
        super().resizeEvent(e)

    # ---- talking to MaxScript -----------------------------------------------------------------------------

    def act(self, code, refresh=True):
        """Runs MaxScript for a button. Errors show here instead of in a MaxScript error window."""
        if self._busy:
            return None
        self._busy = True
        result = None
        try:
            self.mx.ensure_host()
            result = self.mx.run(code)
        except MaxError as e:
            self.lbl_status.setText("Something went wrong. Details are in the MaxScript Listener and the log.")
            print("V1 Car Rig panel: " + code + "\n" + str(e))
            QtWidgets.QMessageBox.warning(self, "Car Rig", "That didn't work:\n\n%s\n\nThe log has the details "
                                          "(Testing > Log in the classic window)." % str(e)[:600])
        finally:
            self._busy = False
        if refresh:
            self.poll(force=True)
        return result

    def later(self, code):
        """Runs code once the current click or drag has finished: the car list is rebuilt afterwards, and the
        widget that sent the signal must not be deleted while Qt is still inside it."""
        QtCore.QTimer.singleShot(0, lambda: self.act(code))

    def set_flag(self, control, st):
        self.act("MaxCarRig_UI.%s.checked = %s" % (control, mxb(st)))

    def set_value(self, control, v, key, raw=False):
        """Copies a field to the classic control, only when it really changed. key is the state's name for it, or
        (panel, name) for the right-hand panels; control is MaxCarRig_UI's unless it names its rollout."""
        if self._updating:
            return
        old = self.state.get(key[0], {}).get(key[1]) if isinstance(key, tuple) else self.state.get(key)
        if old is not None and abs(float(old) - float(v)) < 1e-6:
            return
        owner = "" if control.startswith("MaxCarRig_") else "MaxCarRig_UI."
        self.act("%s%s%s = %s" % (owner, control, "" if raw else ".value", v))

    def poll(self, force=False):
        if self._busy or not self.isVisible() and not force:
            return
        try:
            if rt.isAnimPlaying():
                return
        except Exception:
            pass
        try:
            if not self.mx.host_open():
                self.mx.ensure_host()
            raw = self.mx.run("MaxCarRig_UI.pyState()")
            self._failures = 0
        except MaxError as e:
            self._failures += 1
            self.lbl_status.setText("Can't read the tool. Close this panel and press SCR again.")
            if self._failures == 1:
                self.log_problem("reading the tool", e)
            return
        if raw == self._raw and not force:
            return
        self._raw = raw
        # A bad state used to stop the panel updating with no word anywhere (lists stayed as they were when
        # it opened). Now the reason goes to the tool's log and the status bar, and the next poll tries again.
        try:
            self.state = json.loads(raw)
        except ValueError as e:
            # MaxScript can print undefined, nan or 1.#INF where a number should be: read those as 0.
            self.log_problem("reading the state", e)
            try:
                self.state = json.loads(re.sub(r'(?<=[:\[,])\s*(undefined|-?nan(\(ind\))?|-?1\.#(INF|IND|QNAN)\d*|-?inf)\s*(?=[,\]}])',
                                               "0", raw, flags=re.I))
            except ValueError:
                return
        self._updating = True
        try:
            self.show_state()
        finally:
            self._updating = False

    def log_problem(self, what, e):
        import traceback
        text = "%s: %s" % (type(e).__name__, e)
        if text == getattr(self, "_last_problem", None):
            return
        self._last_problem = text
        self.lbl_status.setText("Panel problem %s. Testing > Log has it." % what)
        detail = (text + " | " + traceback.format_exc().strip().replace("\n", " / "))[:1500]
        print("V1 Car Rig panel: " + detail)
        try:
            safe = detail.replace("\\", "/").replace('"', "'")
            rt.execute('MaxCarRig_UI.logLine "Panel problem %s: %s"' % (what, safe))
        except Exception:
            pass

    # ---- showing the state --------------------------------------------------------------------------------

    def show_state(self):
        # Each part is shown on its own: one bad value used to stop every part after it, so the Paths list and
        # Instances stayed as they were when the panel opened. A failing part is logged and the rest still update.
        s = self.state
        unit = SHORT_UNITS.get(str(s.get("units", "")).lower(), s.get("units", ""))
        for name, fn in (("header", self.show_header), ("cars", self.show_cars), ("selected car", self.show_selected),
                         ("paths", self.show_paths), ("ground", lambda: self.show_ground(unit)),
                         ("options", self.show_options), ("right panels", lambda: self.show_right(unit))):
            try:
                fn()
            except Exception as e:
                self.log_problem("showing " + name, e)

    def show_header(self):
        s = self.state
        cars = s["cars"]
        self.dock.setWindowTitle("V1 Simple Car Rig " + s["version"])
        self.lbl_counts.setText("%d car%s · %d rig%s" % (len(cars), "" if len(cars) == 1 else "s",
                                                          s["rigs"], "" if s["rigs"] == 1 else "s"))
        self.lbl_version.setText("V1 Simple Car Rig v%s (%s)" % (s["version"], s["build"]))
        unit = SHORT_UNITS.get(s["units"].lower(), s["units"])
        self.lbl_scene.setText(unit + " ·")
        self.lbl_range.setText("· %d–%d" % (s["start"], s["end"]))
        self.show_fps(int(s["fps"]))

    def show_options(self):
        s = self.state
        unit = SHORT_UNITS.get(s["units"].lower(), s["units"])
        simple = s["mode"] == 1
        self.sec_ground.body.setEnabled(not simple)
        self.sec_options.body.setEnabled(not simple)
        set_spin(self.sp_ahead, s["ahead"], unit)
        set_spin(self.sp_steer, s["steer"])
        set_spin(self.sp_bank, s["bank"])
        set_combo(self.dd_centre, s["centre"] - 1)
        set_combo(self.dd_fwd, s["fwd"] - 1)
        self.seg_mode.set_value(s["mode"])
        all_cars = s["allCars"]
        self.cb_all.setChecked(all_cars)
        self.btn_build.setText("Build all" if all_cars else "Build")
        self.btn_refresh.setText("Refresh all" if all_cars else "Refresh")
        self.btn_remove.setText("Remove all" if all_cars else "Remove")
        self.cb_layers.setChecked(s["ownLayers"])
        self.cb_proxies.setChecked(s["proxies"])
        self.cb_fast.setChecked(s["fast"])
        self.cb_spread_built.setChecked(s["spreadBuilt"])
        self.cb_spread_gap.setChecked(s["spreadGap"])

    def show_right(self, unit):
        s = self.state
        edit = s.get("edit")
        has_rig = bool(s.get("editRig")) and edit is not None
        self.lbl_edit_rig.setText(s.get("editRig") or "No rig selected")
        self.lbl_edit_hint.setVisible(not has_rig)
        self.edit_body.setEnabled(has_rig)
        if edit is not None:
            self.edit_chips.set_names(edit["grounds"])
            self.lbl_edit_noground.setVisible(not edit["grounds"])
            self.seg_edit_mode.set_value(edit["mode"])
            for key, name in (("offSide", "side"), ("offFwd", "fwd"), ("offZ", "z")):
                set_spin(self.sp_off[key], edit[name], unit)
        traffic = s.get("traffic")
        if traffic is not None:
            self.show_traffic(traffic)
        self.tr_body_enabled(traffic)
        matte = s.get("matte")
        if matte is not None:
            self.seg_matte.set_value(matte["mode"])
            set_spin(self.sp_matte_first, matte["first"])
            set_spin(self.sp_matte_last, matte["last"])
            self.sp_matte_last.setVisible(matte["mode"] == 3)
            self.lbl_matte_to.setVisible(matte["mode"] == 3)
        bake = s.get("bake")
        if bake is not None:
            self.seg_bake.set_value(bake["range"])
            set_spin(self.sp_bake_from, bake["from"])
            set_spin(self.sp_bake_to, bake["to"])
            for w in (self.sp_bake_from, self.sp_bake_to):
                w.setEnabled(bake["range"] == 2)
            self.cb_bake_all.setChecked(bake["all"])
            self.cb_bake_replace.setChecked(bake["replace"])
            self.btn_bake.setText("Bake all copies" if bake["all"] else "Bake copy")
            self.btn_bake_all.setText("Bake all for Vantage" if bake["all"] else "Bake for Vantage")
        test = s.get("test")
        if test is not None:
            self.seg_test.set_value(test["scene"])
            parts = []
            for key, word in (("pass", "pass"), ("warn", "warn"), ("fail", "fail")):
                if test[key]:
                    parts.append("%d %s" % (test[key], word))
            self.lbl_test.setText(" · ".join(parts))

    def show_cars(self):
        s = self.state
        cars = s["cars"]
        chosen = s["chosen"]
        cur = chosen[0] if chosen else 0
        part = chosen[1] if len(chosen) > 1 else 0
        picks = set(s["picks"]) or ({cur} if cur else set())
        bar = self.tree.verticalScrollBar().value()
        self.tree.clear()
        muted = QtGui.QBrush(QtGui.QColor(MUTED))
        warn = QtGui.QBrush(QtGui.QColor(WARN))
        current = None
        for i, car in enumerate(cars, 1):
            slots = car["slots"]
            name = slots[0] or "(no body)"
            if car["speed"] > 0:
                speed = "%g %s" % (round(car["speed"], 1), UNIT_NAMES.get(car["unit"], ""))
                if car["frames"] > 0:
                    speed += ", %d fr" % car["frames"]
            else:
                speed = ""
            status = car["status"]
            if car["built"] and "NO GROUND" in status:
                status_text, brush = "Built, no ground", warn
            elif car["built"]:
                status_text, brush = "Built", muted
            elif status:
                status_text, brush = status, warn
            elif car["missing"]:
                status_text, brush = "%d missing" % car["missing"], warn
            else:
                status_text, brush = "Ready", None
            item = QtWidgets.QTreeWidgetItem([name, str(car["id"]) if car["id"] else "", speed, status_text])
            item.setData(0, Qt.UserRole, i)
            item.setIcon(0, swatch_icon(car["colour"]))
            item.setToolTip(0, name + ("  (rig %s)" % car["rig"] if car["rig"] else "") +
                            ("  + %d objects" % car["objects"] if car["objects"] and not car["built"] else ""))
            item.setToolTip(3, status or status_text)
            if brush is not None:
                item.setForeground(3, brush)
            if car["built"]:
                item.setForeground(0, muted)
            self.tree.addTopLevelItem(item)
            if i in picks:
                item.setSelected(True)
            if i == cur:
                current = item
                detail = QtWidgets.QTreeWidgetItem()
                detail.setFlags(Qt.ItemIsEnabled)
                item.addChild(detail)
                detail.setFirstColumnSpanned(True)
                grid = self.slot_grid(i, car, part)
                detail.setSizeHint(0, grid.sizeHint())
                self.tree.setItemWidget(detail, 0, grid)
                item.setExpanded(True)
        if current is not None:
            self.tree.setCurrentItem(current, 0, QtCore.QItemSelectionModel.NoUpdate)
        fit_height(self.tree, 4, 460)
        self.tree.verticalScrollBar().setValue(bar)

    def slot_grid(self, c, car, part):
        w = QtWidgets.QWidget()
        w.setStyleSheet("background: transparent;")
        grid = QtWidgets.QGridLayout(w)
        grid.setContentsMargins(px(22), px(2), px(6), px(6))
        grid.setHorizontalSpacing(px(6))
        grid.setVerticalSpacing(px(2))
        places = {1: (0, 0), 2: (0, 1), 3: (0, 2), 7: (1, 0), 4: (1, 1), 5: (1, 2), 6: (2, 0)}
        for k, (r, col) in places.items():
            name = car["slots"][k - 1]
            if name:
                text = name
            elif k <= 5:
                text = "missing"
            elif k == 6:
                text = "made at build"
            else:
                text = "straight 30 m, made at build"
            grid.addWidget(label(SLOT_LABELS[k - 1], "small"), r, col * 2)
            b = SlotButton(self, c, k, text)
            b.setChecked(k == part)
            b.setToolTip(text + "\n\nClick to pick this part, then use Pick part or Clear part. Double-click selects it in the "
                         "scene. Drag it onto another part, or onto another car, to swap them.")
            if not name and k <= 5:
                b.setStyleSheet("color: %s;" % WARN)
            elif not name or car["built"]:
                b.setStyleSheet("color: %s;" % MUTED)
            b.clicked.connect(lambda checked=False, kk=k: self.select_part(c, kk))
            grid.addWidget(b, r, col * 2 + 1)
        for col in (1, 3, 5):
            grid.setColumnStretch(col, 1)
        return w

    def show_selected(self):
        s = self.state
        chosen = s["chosen"]
        cars = s["cars"]
        has = bool(chosen) and chosen[0] <= len(cars)
        picks = s["picks"]
        if len(picks) > 1:
            title = "%d cars" % len(picks)
        elif has:
            title = cars[chosen[0] - 1]["slots"][0] or "Car %d" % chosen[0]
        else:
            title = "Selected car"
        self.sec_selected.set_title(title)
        for w in (self.btn_colour, self.sp_matte, self.sp_speed, self.dd_unit, self.sp_frames):
            w.setEnabled(has)
        if not has:
            self.btn_colour.setStyleSheet("")
            return
        car = cars[chosen[0] - 1]
        r, g, b = car["colour"]
        self.btn_colour.setStyleSheet("QPushButton#swatch { background: rgb(%d,%d,%d); }" % (r, g, b))
        set_spin(self.sp_matte, car["id"])
        set_spin(self.sp_speed, car["speed"])
        set_combo(self.dd_unit, (car["unit"] or 1) - 1)
        set_spin(self.sp_frames, car["frames"])

    def show_paths(self):
        cur = self.paths.currentItem()
        keep = cur.text(0) if cur is not None else None
        self.paths.clear()
        for p in self.state["paths"]:
            m = p["metres"]
            length = "%.2f km" % (m / 1000.0) if m >= 1000 else "%.0f m" % m
            cars = ", ".join("Car " + x.strip() for x in p["cars"].split(",") if x.strip()) or "no cars"
            item = QtWidgets.QTreeWidgetItem([p["name"], length, cars])
            item.setToolTip(2, cars)
            self.paths.addTopLevelItem(item)
            if p["name"] == keep:
                self.paths.setCurrentItem(item)
        fit_height(self.paths, 2, 260)

    def show_ground(self, unit):
        s = self.state
        set_spin(self.sp_ray, s["ray"], unit)
        self.seg_ground.set_value(s["groundMode"])
        self.ground_chips.set_names(s["grounds"])
        self.lbl_no_ground.setVisible(not s["grounds"])

    # ---- user actions -------------------------------------------------------------------------------------

    def on_tree_selection(self):
        if self._updating:
            return
        picks = sorted(it.data(0, Qt.UserRole) for it in self.tree.selectedItems() if it.data(0, Qt.UserRole))
        cur_item = self.tree.currentItem()
        cur = cur_item.data(0, Qt.UserRole) if cur_item is not None else 0
        if cur not in picks:
            cur = picks[-1] if picks else 0
        self.later("MaxCarRig_UI.pySelect %d %s 0" % (cur or 0, mx_ints(picks)))

    def on_tree_double(self, item, col):
        car = item.data(0, Qt.UserRole)
        if car:
            self.show_part(car, 1)

    def select_part(self, c, k):
        chosen = self.state.get("chosen") or []
        if len(chosen) > 1 and chosen[0] == c and chosen[1] == k:
            k = 0
        self.later("MaxCarRig_UI.pySelect %d %s %d" % (c, mx_ints(self.state.get("picks") or [c]), k))

    def show_part(self, c, k):
        self.act("MaxCarRig_UI.pyShowPart %d %d" % (c, k), refresh=False)

    def swap(self, a, b):
        bb = "#(%d)" % b[0] if b[1] == 0 else "#(%d, %d)" % b
        self.later("MaxCarRig_UI.swapSlots #(%d, %d) %s" % (a[0], a[1], bb))

    def pick_part(self):
        chosen = self.state.get("chosen") or []
        if len(chosen) < 2:
            self.act("MaxCarRig_UI.say \"Click a part of the car first (Body, a wheel, BOTTOM or Path), then Pick part.\"",
                     refresh=False)
            return
        self.lbl_status.setText("Pick the part in a viewport. Right-click or Esc cancels.")
        self.act("(local o = pickObject(); if isValidNode o do MaxCarRig_UI.doPickSlot o)")
        self.lbl_status.setText("Ready")

    def pick_bottom(self):
        if not self.state.get("chosen"):
            self.act("MaxCarRig_UI.say \"Select a car in the list first.\"", refresh=False)
            return
        self.lbl_status.setText("Pick the BOTTOM helper in a viewport. Right-click or Esc cancels.")
        self.act("(local o = pickObject(); if isValidNode o do MaxCarRig_UI.doPickBottom o)")
        self.lbl_status.setText("Ready")

    def pick_colour(self):
        chosen = self.state.get("chosen")
        if not chosen:
            return
        r, g, b = self.state["cars"][chosen[0] - 1]["colour"]
        col = QtWidgets.QColorDialog.getColor(QtGui.QColor(r, g, b), self, "Car colour")
        if col.isValid():
            self.act("MaxCarRig_UI.doCarColour (color %d %d %d)" % (col.red(), col.green(), col.blue()))

    def set_matte(self):
        if self._updating or not self.state.get("chosen"):
            return
        car = self.state["cars"][self.state["chosen"][0] - 1]
        v = self.sp_matte.value()
        if v != car["id"]:
            self.act("(MaxCarRig_UI.spMatte.value = %d; MaxCarRig_UI.doCarMatte %d)" % (v, v))

    def set_speed(self, what):
        """Speed for the picked cars, as the classic Selected car fields do: a speed change always applies, a unit
        or frames change only while a speed is set."""
        if self._updating or not self.state.get("chosen"):
            return
        car = self.state["cars"][self.state["chosen"][0] - 1]
        v, u, f = self.sp_speed.value(), self.dd_unit.currentIndex() + 1, self.sp_frames.value()
        same = abs(v - car["speed"]) < 1e-6 and (u == car["unit"] or car["speed"] == 0) and f == car["frames"]
        if same or (what != "speed" and v <= 0):
            return
        self.act("(MaxCarRig_UI.spCarSpeed.value = %s; MaxCarRig_UI.ddCarUnit.selection = %d; "
                 "MaxCarRig_UI.spCarFrames.value = %d; MaxCarRig_UI.applyCarSpeed())" % (v, u, f))

    def remove_path(self):
        item = self.paths.currentItem()
        if item is None:
            self.lbl_status.setText("Click a path in the list first.")
            return
        i = self.paths.indexOfTopLevelItem(item) + 1
        self.act("(MaxCarRig_UI.lbPaths.selection = %d; MaxCarRig_UI.doPathDel())" % i)

    def remove_ground(self):
        i = self.ground_chips.picked()
        if not i:
            self.lbl_status.setText("Click a ground object first.")
            return
        self.act("(MaxCarRig_UI.lbGround.selection = %d; MaxCarRig_UI.doGroundDel())" % i)

    # ---- frame rate ----------------------------------------------------------------------------------------

    FPS_CHOICES = (24, 25, 30, 50, 60)

    def show_fps(self, fps):
        if self.dd_fps.view().isVisible():
            return
        rates = sorted(set(self.FPS_CHOICES) | {fps})
        items = ["%d fps" % r for r in rates] + ["Custom..."]
        if [self.dd_fps.itemText(i) for i in range(self.dd_fps.count())] != items:
            self.dd_fps.clear()
            self.dd_fps.addItems(items)
            for i, r in enumerate(rates):
                self.dd_fps.setItemData(i, r)
        self.dd_fps.setCurrentIndex(rates.index(fps))

    def pick_fps(self, i):
        old = int(self.state.get("fps", 25))
        new = self.dd_fps.itemData(i)
        if new is None:
            new, ok = QtWidgets.QInputDialog.getInt(self, "Frame rate", "Frames per second:", old, 1, 240)
            if not ok:
                self.show_fps(old)
                return
        if new == old:
            return
        start, end = self.state.get("start", 0), self.state.get("end", 0)
        msg = ("Set the scene to %d fps?\n\nAnimation keeps its timing in seconds, so the cars keep their speeds. "
               "Frame numbers change: frames %d–%d become about %d–%d." %
               (new, start, end, round(start * new / float(old)), round(end * new / float(old))))
        if QtWidgets.QMessageBox.question(self, "Frame rate", msg) != QtWidgets.QMessageBox.Yes:
            self.show_fps(old)
            return
        now = self.act("(frameRate = %d; MaxCarRig_UI.logLine (\"Frame rate set from %d to \" + frameRate as string + \" fps from the panel\"); frameRate)" % (new, old))
        if now == new:
            self.lbl_status.setText("Scene set to %d fps." % new)
        else:
            QtWidgets.QMessageBox.warning(self, "Frame rate", "3ds Max kept %s fps. Set it in Time Configuration instead." % now)

    # ---- presets -------------------------------------------------------------------------------------------

    def preset_dir(self):
        folder = os.path.join(str(rt.execute("getDir #userScripts")), "V1_SimpleCarRig", "presets")
        os.makedirs(folder, exist_ok=True)
        return folder

    def fill_presets(self, pick=None):
        keep = pick or self.dd_preset.currentText()
        names = sorted(os.path.splitext(os.path.basename(f))[0] for f in glob.glob(os.path.join(self.preset_dir(), "*.json")))
        self.dd_preset.clear()
        self.dd_preset.addItems(names)
        if keep in names:
            self.dd_preset.setCurrentIndex(names.index(keep))
        self.dd_preset.setPlaceholderText("No presets saved yet")

    def save_preset(self):
        s = self.state
        name, ok = QtWidgets.QInputDialog.getText(self, "Save preset", "Preset name:", text=self.dd_preset.currentText())
        name = "".join(ch for ch in name if ch not in '\\/:*?"<>|').strip()
        if not ok or not name:
            return
        path = os.path.join(self.preset_dir(), name + ".json")
        if os.path.exists(path) and QtWidgets.QMessageBox.question(
                self, "Save preset", "Replace the preset %s?" % name) != QtWidgets.QMessageBox.Yes:
            return
        metre = s["metre"] or 1.0
        data = {"tool": {"mode": s["mode"], "groundMode": s["groundMode"], "ray": s["ray"] / metre,
                         "ahead": s["ahead"] / metre, "steer": s["steer"], "bank": s["bank"], "centre": s["centre"],
                         "fwd": s["fwd"], "ownLayers": s["ownLayers"], "proxies": s["proxies"], "fast": s["fast"],
                         "spreadBuilt": s["spreadBuilt"], "spreadGap": s["spreadGap"]},
                "version": s["version"]}
        if s.get("matte"):
            data["matte"] = s["matte"]
        chosen = s.get("chosen")
        if chosen and chosen[0] <= len(s["cars"]):
            car = s["cars"][chosen[0] - 1]
            if car["speed"] > 0:
                data["car"] = {"speed": car["speed"], "unit": car["unit"], "frames": car["frames"]}
        try:
            rig = json.loads(self.mx.run("MaxCarRig_UI.rigPresetText()"))
        except (MaxError, ValueError):
            rig = {}
        if rig:
            data["rig"] = rig
        with open(path, "w", encoding="utf-8") as f:
            json.dump(data, f, indent=2)
        self.fill_presets(name)
        self.lbl_status.setText("Saved preset %s%s." % (name, "" if rig else " (no rig selected, so no rig settings)"))

    def load_preset(self):
        name = self.dd_preset.currentText()
        if not name:
            self.lbl_status.setText("No preset picked. Save one first.")
            return
        try:
            with open(os.path.join(self.preset_dir(), name + ".json"), encoding="utf-8") as f:
                data = json.load(f)
        except (OSError, ValueError) as e:
            QtWidgets.QMessageBox.warning(self, "Car Rig", "Can't read the preset %s:\n\n%s" % (name, e))
            return
        s = self.state
        metre = s["metre"] or 1.0
        t = data.get("tool", {})
        lines = []
        for key, code in (("mode", "MaxCarRig_UI.rbMode.state = %d"), ("groundMode", "MaxCarRig_UI.rbGround.state = %d"),
                          ("centre", "MaxCarRig_UI.ddCentre.selection = %d"), ("fwd", "MaxCarRig_UI.ddFwd.selection = %d")):
            if key in t:
                lines.append(code % int(t[key]))
        for key, control, scale in (("ray", "spRay", metre), ("ahead", "spAhead", metre), ("steer", "spSteer", 1.0),
                                    ("bank", "spBank", 1.0)):
            if key in t:
                lines.append("MaxCarRig_UI.%s.value = (%r)" % (control, float(t[key]) * scale))
        for key, control in (("ownLayers", "cbRigLayer"), ("spreadBuilt", "cbSpreadBuilt"), ("spreadGap", "cbSpreadGap")):
            if key in t:
                lines.append("MaxCarRig_UI.%s.checked = %s" % (control, mxb(t[key])))
        if "proxies" in t and bool(t["proxies"]) != s["proxies"]:
            lines.append("MaxCarRig_UI.cbProxy.checked = %s; undo \"Car rig proxies\" on (MaxCarRig_UI.setProxies %s)"
                         % (mxb(t["proxies"]), mxb(t["proxies"])))
        if "fast" in t and bool(t["fast"]) != s["fast"]:
            lines.append("MaxCarRig_UI.cbFast.checked = %s; MaxCarRig_UI.doFast %s" % (mxb(t["fast"]), mxb(t["fast"])))
        lines.append("MaxCarRig_UI.refreshUI()")
        matte = data.get("matte")
        if matte:
            lines.append("MaxCarRig_Matte.rbMatte.state = %d; MaxCarRig_Matte.spMatteFirst.value = %d; "
                         "MaxCarRig_Matte.spMatteLast.value = %d; MaxCarRig_Matte.spMatteLast.enabled = %s"
                         % (int(matte["mode"]), int(matte["first"]), int(matte["last"]), mxb(int(matte["mode"]) == 3)))
        car = data.get("car")
        if car and s.get("chosen"):
            lines.append("MaxCarRig_UI.spCarSpeed.value = (%r); MaxCarRig_UI.ddCarUnit.selection = %d; "
                         "MaxCarRig_UI.spCarFrames.value = %d; MaxCarRig_UI.applyCarSpeed()"
                         % (float(car["speed"]), int(car["unit"]) or 1, int(car["frames"])))
        rig = data.get("rig") or {}
        if rig:
            lines.append("MaxCarRig_UI.applyRigPreset undefined %s" % rig_arrays(rig))
        self.act("(\n" + "\n".join(lines) + "\n)")
        self.active_rig = rig or None
        self.lbl_status.setText("Loaded preset %s.%s" % (name, " Its rig settings also go on rigs you build now."
                                                         if rig else ""))

    def delete_preset(self):
        name = self.dd_preset.currentText()
        if not name:
            return
        if QtWidgets.QMessageBox.question(self, "Delete preset", "Delete the preset %s?" % name) != \
                QtWidgets.QMessageBox.Yes:
            return
        try:
            os.remove(os.path.join(self.preset_dir(), name + ".json"))
        except OSError as e:
            QtWidgets.QMessageBox.warning(self, "Car Rig", "Can't delete %s:\n\n%s" % (name, e))
        self.active_rig = None
        self.fill_presets()
        self.lbl_status.setText("Deleted preset %s." % name)

    def build(self):
        self.act("MaxCarRig_UI.doBuild()")
        if self.active_rig:
            self.act("MaxCarRig_UI.applyRigPreset MaxCarRig_UI.builtNow %s" % rig_arrays(self.active_rig))

    def remove_edit_ground(self):
        i = self.edit_chips.picked()
        if not i:
            self.lbl_status.setText("Click one of the rig's ground objects first.")
            return
        self.act("(MaxCarRig_Change.lbEditGround.selection = %d; MaxCarRig_Change.doEditDel())" % i)

    def pick_edit_path(self):
        self.lbl_status.setText("Pick the new spline in a viewport. Right-click or Esc cancels.")
        self.act("(local o = pickObject filter:MaxCarRig_Change.isShape; if isValidNode o do MaxCarRig_Change.doEditPath o)")
        self.lbl_status.setText("Ready")

    def pick_edit_bottom(self):
        if not self.state.get("editRig"):
            self.lbl_status.setText("Select a rig rectangle first.")
            return
        self.lbl_status.setText("Pick the new BOTTOM in a viewport. Right-click or Esc cancels.")
        self.act("(local o = pickObject(); if isValidNode o do MaxCarRig_Change.doEditBottom o)")
        self.lbl_status.setText("Ready")

    def set_offset(self, key):
        if self._updating or self.state.get("edit") is None:
            return
        name = {"offSide": "side", "offFwd": "fwd", "offZ": "z"}[key]
        v = self.sp_off[key].value()
        if abs(v - self.state["edit"][name]) < 1e-6:
            return
        control = {"offSide": "spOffSide", "offFwd": "spOffFwd", "offZ": "spOffZ"}[key]
        self.act("(MaxCarRig_Change.%s.value = %s; MaxCarRig_Change.offsetRigs #%s (%s))" % (control, v, key, v))

    def show_classic(self):
        self.act("MaxCarRig_showClassic()", refresh=False)


def fit_height(tree, min_rows, most):
    """Sizes a list to its rows (at least min_rows high, at most most pixels), so the panel scrolls instead."""
    row = max(tree.sizeHintForRow(0), px(24)) if tree.topLevelItemCount() else px(24)
    h = tree.header().sizeHint().height() + px(14)
    rows = 0
    for i in range(tree.topLevelItemCount()):
        item = tree.topLevelItem(i)
        h += row
        rows += 1
        for k in range(item.childCount()):
            w = tree.itemWidget(item.child(k), 0)
            h += w.sizeHint().height() if w is not None else row
    h += max(0, min_rows - rows) * row
    tree.setFixedHeight(min(h, most))


def rig_arrays(rig):
    """A preset's rig settings as two MaxScript arrays: names and values."""
    keys = "#(" + ", ".join("#" + k for k in rig) + ")"
    vals = "#(" + ", ".join(mxb(v) if isinstance(v, bool) else "(%r)" % float(v) for v in rig.values()) + ")"
    return keys + " " + vals


def mxb(st):
    return "true" if st else "false"


def mx_ints(values):
    return "#(" + ", ".join(str(int(v)) for v in values) + ")"


def swatch_icon(rgb):
    pm = QtGui.QPixmap(24, 24)
    pm.fill(Qt.transparent)
    p = QtGui.QPainter(pm)
    p.setRenderHint(QtGui.QPainter.Antialiasing)
    p.setPen(Qt.NoPen)
    p.setBrush(QtGui.QColor(*rgb))
    p.drawRoundedRect(QtCore.QRectF(1, 1, 22, 22), 4, 4)
    p.end()
    return QtGui.QIcon(pm)


def set_spin(w, v, unit=None):
    if unit is not None and isinstance(w, QtWidgets.QDoubleSpinBox):
        w.setSuffix(" " + unit)
    if w.hasFocus():
        return
    w.blockSignals(True)
    w.setValue(v)
    w.blockSignals(False)


def set_combo(w, i):
    if w.hasFocus() and w.view().isVisible():
        return
    w.blockSignals(True)
    w.setCurrentIndex(max(0, i))
    w.blockSignals(False)


class CarRigDock(QtWidgets.QDockWidget):
    def __init__(self, parent):
        super().__init__(parent)
        self.setObjectName(DOCK_NAME)
        self.setWindowTitle("V1 Simple Car Rig")
        self.setAllowedAreas(Qt.LeftDockWidgetArea | Qt.RightDockWidgetArea)
        self.replaced = False
        self.panel = CarRigPanel(self)
        self.setWidget(self.panel)
        allow_typing = getattr(qtmax, "DisableMaxAcceleratorsOnFocus", None)
        if allow_typing is not None:
            allow_typing(self, True)

    def closeEvent(self, e):
        self.panel.timer.stop()
        settings = self.panel.settings
        settings.setValue("floating", self.isFloating())
        if self.isFloating():
            settings.setValue("geometry", self.saveGeometry())
        # A dock replaced by a newer one leaves the tool window alone: the new panel already uses it.
        if not self.replaced:
            try:
                rt.execute("try (destroyDialog MaxCarRig_Main) catch ()")
            except Exception:
                pass
        super().closeEvent(e)


def show():
    global SCALE
    try:
        SCALE = int(QtCore.QSettings("Visualisation One", "V1 Simple Car Rig").value("scale", 100)) / 100.0
    except (TypeError, ValueError):
        SCALE = 1.0
    main = qtmax.GetQMaxMainWindow()
    for old in main.findChildren(QtWidgets.QDockWidget, DOCK_NAME):
        old.replaced = True
        old.close()
        old.deleteLater()
    dock = CarRigDock(main)
    main.addDockWidget(Qt.RightDockWidgetArea, dock)
    settings = dock.panel.settings
    floating = settings.value("floating")
    dock.setFloating(floating is None or floating in (True, "true"))
    geometry = settings.value("geometry")
    if dock.isFloating():
        if geometry is None or not dock.restoreGeometry(geometry):
            screen = main.screen().availableGeometry()
            w, h = min(1080, screen.width() - 80), min(980, screen.height() - 80)
            dock.setGeometry(screen.x() + (screen.width() - w) // 2, screen.y() + 40, w, h)
    dock.show()
    dock.raise_()
    import __main__
    __main__.v1_carrig_dock = dock
    rt.execute("MaxCarRig_pyOK = true")


show()
