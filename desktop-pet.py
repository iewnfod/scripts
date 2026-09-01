#!/usr/bin/env python3
"""Desktop Pet — 桌面悬浮宠物 (兼容 Hermes petdex 规范)

完全复用 Hermes 的宠物资产:
  ~/.hermes/pets/<slug>/pet.json          — 元数据 (displayName 等)
  ~/.hermes/pets/<slug>/spritesheet.png   — 精灵图 (8列 x 8/9行, 每帧 192x208)

任何 `hermes pets install <slug>` 装的宠物, 本脚本自动识别, 无需单独适配。

用法:
  desktop-pet.py [slug] [--scale 1.0] [--x X --y Y] [--fps 12] [--list]

操作:
  左键拖拽移动 | 滚轮缩放 | 右键菜单 (状态切换/放大缩小/退出)
"""
import os, sys, glob, json, argparse
import gi
gi.require_version('Gtk', '3.0')
gi.require_version('Gdk', '3.0')
from gi.repository import Gtk, Gdk, GLib, GdkPixbuf

PETS_DIR = os.path.expanduser('~/.hermes/pets')
FRAME_W, FRAME_H = 192, 208
DEFAULT_FPS = 12

# Hermes 规范 (agent/pet/constants.py):
# CODEX_STATE_ROWS: 8列x9行 1536x1872
CODEX_STATE_ROWS = ['idle', 'running-right', 'running-left', 'waving',
                    'jumping', 'failed', 'waiting', 'running', 'review']
# LEGACY_STATE_ROWS: 旧格式 8 行
LEGACY_STATE_ROWS = ['idle', 'wave', 'run', 'failed', 'review', 'jump', 'extra1', 'extra2']

# Hermes 活动状态名 -> spritesheet 行索引 (按规范别名映射)
STATE_TO_ROW = {
    'idle': 0, 'wave': 3, 'run': 7, 'jump': 4,
    'failed': 5, 'review': 8, 'waiting': 6,
}
FRAMES_PER_STATE = 8  # 每行 8 帧


def pet_display_name(slug, sheet_path):
    """从 pet.json 读 displayName, 失败回退 slug"""
    meta = os.path.join(os.path.dirname(sheet_path), 'pet.json')
    if os.path.isfile(meta):
        try:
            with open(meta, encoding='utf-8') as f:
                return json.load(f).get('displayName', slug)
        except Exception:
            pass
    return slug


def find_pets():
    """扫描 ~/.hermes/pets/, 返回 {slug: (name, sheet_path)}"""
    result = {}
    for d in sorted(glob.glob(os.path.join(PETS_DIR, '*'))):
        if not os.path.isdir(d):
            continue
        slug = os.path.basename(d)
        sheet = os.path.join(d, 'spritesheet.png')
        if os.path.isfile(sheet):
            result[slug] = (pet_display_name(slug, sheet), sheet)
    return result


def detect_sheet_rows(sheet_path):
    """探测 spritesheet 是 9 行 (Codex) 还是 8 行 (Legacy)"""
    try:
        pb = GdkPixbuf.Pixbuf.new_from_file(sheet_path)
        cols = pb.get_width() // FRAME_W
        rows = pb.get_height() // FRAME_H
        if rows >= 9:
            return CODEX_STATE_ROWS
        return LEGACY_STATE_ROWS
    except Exception:
        return CODEX_STATE_ROWS


class PetWindow(Gtk.Window):
    def __init__(self, slug, scale=1.0, x=None, y=None, fps=DEFAULT_FPS):
        super().__init__(type=Gtk.WindowType.POPUP)  # 无边框
        self.set_title('Hermes Desktop Pet')
        self.set_decorated(False)
        self.set_keep_above(True)  # 置顶
        self.set_skip_taskbar_hint(True)
        self.set_app_paintable(True)
        self.set_visual(self.get_screen().get_rgba_visual())

        self.slug = slug
        self.scale = scale
        self.fps = fps
        self.frame_idx = 0
        self.state = 'idle'
        self.dragging = False
        self.drag_off_x = 0
        self.drag_off_y = 0

        self.sheet_path = None
        self.sheet = None
        self.state_rows = CODEX_STATE_ROWS
        self.load_sheet(slug)

        w, h = int(FRAME_W * scale), int(FRAME_H * scale)
        self.set_size_request(w, h)

        self.add_events(Gdk.EventMask.BUTTON_PRESS_MASK |
                        Gdk.EventMask.BUTTON_RELEASE_MASK |
                        Gdk.EventMask.POINTER_MOTION_MASK |
                        Gdk.EventMask.SCROLL_MASK)

        self.menu = Gtk.Menu()
        self._build_menu()

        if x is None or y is None:
            screen = self.get_screen()
            x = screen.get_width() - w - 40
            y = screen.get_height() - h - 60
        self.move(int(x), int(y))

        GLib.timeout_add(int(1000 / fps), self._tick)

        self.connect('draw', self._draw)
        self.connect('button-press-event', self._on_press)
        self.connect('button-release-event', self._on_release)
        self.connect('motion-notify-event', self._on_motion)
        self.connect('scroll-event', self._on_scroll)

    def load_sheet(self, slug):
        self.sheet_path = os.path.join(PETS_DIR, slug, 'spritesheet.png')
        if not os.path.isfile(self.sheet_path):
            raise FileNotFoundError(f'宠物素材不存在: {self.sheet_path}')
        self.sheet = GdkPixbuf.Pixbuf.new_from_file(self.sheet_path)
        self.state_rows = detect_sheet_rows(self.sheet_path)

    def _row_for_state(self, state):
        """按规范把 Hermes 状态名映射到 spritesheet 行索引"""
        if state == 'idle':
            return 0
        row_name = {
            'wave': 'waving', 'run': 'running', 'jump': 'jumping',
            'failed': 'failed', 'review': 'review', 'waiting': 'waiting',
        }.get(state, 'idle')
        if row_name in self.state_rows:
            return self.state_rows.index(row_name)
        # 回退: legacy 名字
        if state in self.state_rows:
            return self.state_rows.index(state)
        return 0

    def _build_menu(self):
        items = [
            ('状态: 发呆 (idle)', 'idle'),
            ('状态: 挥手 (wave)', 'wave'),
            ('状态: 跑步 (run)', 'run'),
            ('状态: 跳跃 (jump)', 'jump'),
            ('状态: 失败 (failed)', 'failed'),
            ('状态: 审查 (review)', 'review'),
            ('状态: 等待 (waiting)', 'waiting'),
            None,
            ('放大', 'zoom_in'),
            ('缩小', 'zoom_out'),
            None,
            ('退出', 'quit'),
        ]
        for item_spec in items:
            if item_spec is None:
                self.menu.append(Gtk.SeparatorMenuItem())
                continue
            label, act = item_spec
            item = Gtk.MenuItem(label=label)
            item.connect('activate', self._menu_act, act)
            self.menu.append(item)
        self.menu.show_all()

    def _menu_act(self, widget, act):
        if act == 'quit':
            Gtk.main_quit()
        elif act == 'zoom_in':
            self.set_scale(self.scale * 1.25)
        elif act == 'zoom_out':
            self.set_scale(self.scale * 0.8)
        elif act in ('idle', 'wave', 'run', 'jump', 'failed', 'review', 'waiting'):
            self.state = act
            self.frame_idx = 0
        self.queue_draw()

    def set_scale(self, scale):
        self.scale = max(0.2, min(3.0, scale))
        self.set_size_request(int(FRAME_W * self.scale), int(FRAME_H * self.scale))

    def _tick(self):
        self.frame_idx = (self.frame_idx + 1) % FRAMES_PER_STATE
        self.queue_draw()
        return True

    def _draw(self, widget, cr):
        # 透明背景
        cr.set_source_rgba(0, 0, 0, 0)
        cr.set_operator(cr.OPERATOR_SOURCE)
        cr.paint()

        row = self._row_for_state(self.state)
        sx = self.frame_idx * FRAME_W
        sy = row * FRAME_H

        cr.save()
        cr.scale(self.scale, self.scale)
        Gdk.cairo_set_source_pixbuf(cr, self.sheet, -sx, -sy)
        cr.rectangle(0, 0, FRAME_W, FRAME_H)
        cr.fill()
        cr.restore()
        return True

    # --- 拖拽 ---
    def _on_press(self, widget, event):
        if event.button == 1:
            self.dragging = True
            self.drag_off_x = event.x
            self.drag_off_y = event.y
        elif event.button == 3:
            self.menu.popup(None, None, None, None, event.button, event.time)
        return True

    def _on_release(self, widget, event):
        self.dragging = False
        return True

    def _on_motion(self, widget, event):
        if self.dragging:
            x, y = self.get_position()
            self.move(int(x + event.x - self.drag_off_x),
                      int(y + event.y - self.drag_off_y))
        return True

    def _on_scroll(self, widget, event):
        if event.direction == Gdk.ScrollDirection.UP:
            self.set_scale(self.scale * 1.1)
        else:
            self.set_scale(self.scale * 0.9)
        self.queue_draw()
        return True


def main():
    ap = argparse.ArgumentParser(description='Hermes 桌面悬浮宠物 (兼容 petdex 规范)')
    ap.add_argument('slug', nargs='?', help='宠物 slug (默认第一个)')
    ap.add_argument('--list', action='store_true', help='列出所有已安装宠物')
    ap.add_argument('--scale', type=float, default=1.0)
    ap.add_argument('--x', type=int, default=None)
    ap.add_argument('--y', type=int, default=None)
    ap.add_argument('--fps', type=int, default=DEFAULT_FPS)
    args = ap.parse_args()

    pets = find_pets()
    if not pets:
        print('没有安装任何宠物. 先安装: hermes pets install <slug>')
        sys.exit(1)

    if args.list:
        print('已安装宠物 (Hermes petdex 规范):')
        for slug, (name, path) in pets.items():
            print(f'  {slug:<24} {name}')
        sys.exit(0)

    slug = args.slug or list(pets.keys())[0]
    if slug not in pets:
        print(f'宠物 "{slug}" 未安装. 可用: {", ".join(pets.keys())}')
        sys.exit(1)

    win = PetWindow(slug, args.scale, args.x, args.y, args.fps)
    win.show_all()
    Gtk.main()


if __name__ == '__main__':
    main()
